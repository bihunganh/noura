"""Actual JPEG/PNG decode/re-encode worker; no Auth, DB, Storage or file input.

Proposed policy only. Hosted worker deployment/rate limits remain separate.
Production callers use normalize_in_worker, not the unisolated pure test helper.
"""
from dataclasses import dataclass,asdict
from concurrent.futures import ThreadPoolExecutor,TimeoutError
import hashlib,importlib.util,io,json,os,pathlib,struct,subprocess,sys

ROOT=pathlib.Path(__file__).resolve().parents[2]
CAPSULE=ROOT/'docs/m3/PROGRESS_M3_NORMALIZER_CODEC_CAPSULE_20261207.json'
class NormalizeFailure(Exception):
    def __init__(self):super().__init__('PRIVATE_PHOTO_NORMALIZATION_UNAVAILABLE')
def need(ok):
    if not ok:raise NormalizeFailure()
def sha(p):return hashlib.sha256(pathlib.Path(p).read_bytes()).hexdigest()
def canonical(v):return json.dumps(v,sort_keys=True,separators=(',',':'))

@dataclass(frozen=True)
class PhotoPolicy:
    version:str='noura-photo-proposal-v01'
    input_bytes:int=10*1024*1024
    pixels:int=20_000_000
    long_edge:int=2048
    output_bytes:int=5*1024*1024
    jpeg_quality:int=85
    memory_bytes:int=512*1024*1024
    seconds:int=15
    def validate(self):
        need(self.version=='noura-photo-proposal-v01')
        need(all(type(v) is int for k,v in asdict(self).items() if k!='version'))
        need(0<self.input_bytes<=10*1024*1024 and 0<self.pixels<=20_000_000 and
             0<self.long_edge<=2048 and 4<=self.output_bytes<=5*1024*1024 and
             self.jpeg_quality==85 and self.memory_bytes==512*1024*1024 and self.seconds==15)

def codec_check():
    c=json.loads(CAPSULE.read_text(encoding='utf-8'))
    need(c['kind']=='NOURA_EXISTING_PILLOW_CODEC_CAPSULE_V1' and c['Pillow']=='13.0.0')
    spec=importlib.util.find_spec('PIL');need(spec is not None)
    base=pathlib.Path(spec.origin).resolve().parent
    need(base.as_posix()==c['PIL_root'])
    inventory={p.relative_to(base).as_posix():sha(p) for p in base.rglob('*') if p.is_file() and p.suffix.lower() in {'.py','.pyd','.dll'}}
    need(inventory==c['PIL_files_sha256'] and sha(sys.executable)==c['Python_sha256'])
    return hashlib.sha256((sha(__file__)+canonical(c)).encode()).hexdigest()

class _Capped(io.BytesIO):
    def __init__(self,limit):super().__init__();self.limit=limit
    def write(self,value):
        need(self.tell()+len(value)<=self.limit);return super().write(value)

def _jpeg_metadata_free(data):
    # Inspect marker segments before entropy data, not a substring-only claim.
    need(data[:2]==b'\xff\xd8' and data[-2:]==b'\xff\xd9');at=2
    while at<len(data):
        need(data[at]==255);at+=1
        while data[at]==255:at+=1
        marker=data[at];at+=1
        if marker in (0xda,0xd9):return
        need(marker not in (0xd8,0x00));size=int.from_bytes(data[at:at+2],'big');need(size>=2 and at+size<=len(data))
        segment=data[at+2:at+size]
        need(marker!=0xfe and (not 0xe0<=marker<=0xef or (marker==0xe0 and segment.startswith(b'JFIF\0'))))
        at+=size
    raise NormalizeFailure()

def normalize_bytes(data,policy=PhotoPolicy()):
    """Unisolated pure helper for trusted synthetic tests. No external IO."""
    try:
        policy.validate();need(type(data) in (bytes,bytearray) and 0<len(data)<=policy.input_bytes)
        build=codec_check()
        from PIL import Image,ImageOps,ImageFile
        need(ImageFile.LOAD_TRUNCATED_IMAGES is False)
        with Image.open(io.BytesIO(data),formats=('JPEG','PNG')) as image:
            need(image.format in ('JPEG','PNG') and image.width>0 and image.height>0 and image.width*image.height<=policy.pixels)
            need(getattr(image,'n_frames',1)==1 and not getattr(image,'is_animated',False))
            image.load()  # Actual full decode, never trust MIME/extension/markers.
            rotated=ImageOps.exif_transpose(image)
            try:
                rotated.thumbnail((policy.long_edge,policy.long_edge),Image.Resampling.LANCZOS)
                if 'A' in rotated.getbands() or 'transparency' in rotated.info:
                    rgba=rotated.convert('RGBA')
                    try:
                        rgb=Image.new('RGB',rgba.size,(255,255,255));rgb.paste(rgba,mask=rgba.getchannel('A'))
                    finally:rgba.close()
                else:rgb=rotated.convert('RGB')
                try:
                    # New pixels-only image prevents EXIF/GPS/XMP/IPTC/ICC/comment
                    # propagation. This strips metadata, not identifying content.
                    clean=Image.frombytes('RGB',rgb.size,rgb.tobytes())
                    try:
                        output=_Capped(policy.output_bytes)
                        clean.save(output,format='JPEG',quality=85,subsampling=2,optimize=False,progressive=False)
                        encoded=output.getvalue();width,height=clean.size
                    finally:clean.close()
                finally:rgb.close()
            finally:rotated.close()
        _jpeg_metadata_free(encoded)
        with Image.open(io.BytesIO(encoded),formats=('JPEG',)) as check:
            check.load();need(check.mode=='RGB' and check.size==(width,height) and len(check.getexif())==0)
        descriptor={'normalization_version':'noura-jpeg-stripped-v1','policy_version':policy.version,
                    'normalizer_build_sha256':build,'width':width,'height':height,
                    'stored_bytes':len(encoded),'content_sha256':hashlib.sha256(encoded).hexdigest()}
        return descriptor,encoded
    except Exception:raise NormalizeFailure() from None

_job_handle=None
def _process_limit(policy):
    global _job_handle
    if os.name=='nt':
        import ctypes
        from ctypes import wintypes as w
        class Basic(ctypes.Structure):
            _fields_=[('ProcessUserTime',ctypes.c_longlong),('JobUserTime',ctypes.c_longlong),('LimitFlags',w.DWORD),('MinWorkingSet',ctypes.c_size_t),('MaxWorkingSet',ctypes.c_size_t),('ActiveProcessLimit',w.DWORD),('Affinity',ctypes.c_size_t),('PriorityClass',w.DWORD),('SchedulingClass',w.DWORD)]
        class IO(ctypes.Structure):_fields_=[(n,ctypes.c_ulonglong) for n in ['ReadOp','WriteOp','OtherOp','ReadBytes','WriteBytes','OtherBytes']]
        class Extended(ctypes.Structure):_fields_=[('Basic',Basic),('IO',IO),('ProcessMemoryLimit',ctypes.c_size_t),('JobMemoryLimit',ctypes.c_size_t),('PeakProcessMemoryUsed',ctypes.c_size_t),('PeakJobMemoryUsed',ctypes.c_size_t)]
        k=ctypes.WinDLL('kernel32',use_last_error=True)
        k.CreateJobObjectW.argtypes=[ctypes.c_void_p,w.LPCWSTR];k.CreateJobObjectW.restype=w.HANDLE
        k.SetInformationJobObject.argtypes=[w.HANDLE,ctypes.c_int,ctypes.c_void_p,w.DWORD];k.SetInformationJobObject.restype=w.BOOL
        k.AssignProcessToJobObject.argtypes=[w.HANDLE,w.HANDLE];k.AssignProcessToJobObject.restype=w.BOOL
        k.GetCurrentProcess.restype=w.HANDLE
        _job_handle=k.CreateJobObjectW(None,None);need(bool(_job_handle))
        limits=Extended();limits.Basic.LimitFlags=0x100;limits.ProcessMemoryLimit=policy.memory_bytes
        need(bool(k.SetInformationJobObject(_job_handle,9,ctypes.byref(limits),ctypes.sizeof(limits))))
        need(bool(k.AssignProcessToJobObject(_job_handle,k.GetCurrentProcess())))
    else:
        import resource
        resource.setrlimit(resource.RLIMIT_AS,(policy.memory_bytes,policy.memory_bytes))
        resource.setrlimit(resource.RLIMIT_CPU,(policy.seconds,policy.seconds))

def normalize_in_worker(data):
    """Pinned child,15s deadline,512MiB process limit; no paths/server credentials."""
    policy=PhotoPolicy();need(type(data) in (bytes,bytearray) and 0<len(data)<=policy.input_bytes);codec_check()
    allowed={'PATH','SYSTEMROOT','WINDIR','TEMP','TMP','USERPROFILE','APPDATA','LOCALAPPDATA','SYSTEMDRIVE'}
    env={k:v for k,v in os.environ.items() if k.upper() in allowed}
    flags=subprocess.CREATE_NO_WINDOW if os.name=='nt' else 0
    p=subprocess.Popen([sys.executable,'-B','-S',str(pathlib.Path(__file__).resolve()),'--worker'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,env=env,creationflags=flags)
    def exchange():
        p.stdin.write(struct.pack('!I',len(data)));p.stdin.write(data);p.stdin.close()
        output=bytearray()
        while True:
            part=p.stdout.read(65536)
            if not part:break
            need(len(output)+len(part)<=policy.output_bytes+4096);output.extend(part)
        need(p.wait(timeout=5)==0 and len(output)>=8)
        n=struct.unpack('!I',output[:4])[0];need(n<=4096 and n+8<=len(output))
        descriptor=json.loads(output[4:4+n]);m=struct.unpack('!I',output[4+n:8+n])[0]
        encoded=bytes(output[8+n:]);need(m==len(encoded)==descriptor['stored_bytes'] and m<=policy.output_bytes)
        need(descriptor['normalizer_build_sha256']==codec_check() and descriptor['content_sha256']==hashlib.sha256(encoded).hexdigest())
        return descriptor,encoded
    try:
        with ThreadPoolExecutor(max_workers=1) as pool:
            future=pool.submit(exchange)
            try:return future.result(timeout=policy.seconds)
            except Exception:
                if p.poll() is None:p.kill()
                p.wait(timeout=5);raise NormalizeFailure() from None
    finally:
        if p.poll() is None:p.kill();p.wait(timeout=5)
        p.stdout.close()
        if not p.stdin.closed:p.stdin.close()

def main():
    if sys.argv[1:]!=['--worker']:return 2
    try:
        # -S suppresses unrelated user-site startup code. Add only the pinned
        # existing Pillow directory; no PYTHONPATH or ambient plugin discovery.
        root=pathlib.Path(json.loads(CAPSULE.read_text())['PIL_root']).parent
        sys.path.append(str(root))
        policy=PhotoPolicy();_process_limit(policy)
        header=sys.stdin.buffer.read(4);need(len(header)==4)
        n=struct.unpack('!I',header)[0];need(0<n<=policy.input_bytes)
        data=sys.stdin.buffer.read(n);need(len(data)==n and not sys.stdin.buffer.read(1))
        descriptor,encoded=normalize_bytes(data,policy);metadata=canonical(descriptor).encode()
        sys.stdout.buffer.write(struct.pack('!I',len(metadata))+metadata+struct.pack('!I',len(encoded))+encoded);sys.stdout.buffer.flush();return 0
    except Exception:return 2
if __name__=='__main__':raise SystemExit(main())
