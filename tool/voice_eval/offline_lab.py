"""Offline Windows QA on public, synthetic sentences. Only generates synthetic audio in memory. No mic or network."""
import ctypes as c
from pathlib import Path
import csv, hashlib, io, json, os, re, time, wave, unicodedata
os.environ["OPENBLAS_NUM_THREADS"]="1"
import av
from fractions import Fraction
base = Path("build/voice-lab8060").resolve()
voice = base / 'espeakng_loader'
synth=c.CDLL(str(voice/'espeak-ng.dll'))
def bind(lib, name, out, *args):
    f=getattr(lib,name);f.argtypes=args;f.restype=out;return f
i,ptr,char=c.c_int,c.c_void_p,c.c_char_p
rate=bind(synth,'espeak_Initialize',i,i,i,char,i)(2,0,bytes(voice/'espeak-ng-data'),0x8000)
assert 8000<=rate<=48000,rate
assert bind(synth,'espeak_SetVoiceByName',i,char)(b'vi')==0
callback=c.CFUNCTYPE(i,ptr,i,ptr)
frames=[]
@callback
def collect(samples,n,_):
    if samples and n>0: frames.append(c.string_at(samples,2*n))
    return 0
bind(synth,'espeak_SetSynthCallback',None,callback)(collect)
say=bind(synth,'espeak_Synth',i,char,c.c_size_t,i,i,i,i,ptr,ptr)
def audio(text):
    frames.clear()
    b=text.encode()
    assert say(b,len(b)+1,0,1,0,1|0x1000,None,None)==0
    buf=b''.join(frames)
    assert buf
    f=av.AudioFrame('s16','mono',len(buf)//2)
    f.sample_rate=rate;f.time_base=Fraction(1,rate);f.pts=0;f.planes[0].update(buf)
    res=av.AudioResampler(format='s16', layout='mono',rate=16000)
    pcm=b''.join(bytes(p.planes[0])[:p.samples*2] for p in res.resample(f)+res.resample(None))
    assert 8000<=len(pcm)<=640000
    out=io.BytesIO()
    with wave.open(out,'wb') as w:
        w.setparams((1,2,16000,0,'NONE','not compressed')); w.writeframes(pcm)
    return out.getvalue()
v=c.CDLL(str(base/'vosk/libvosk.dll'))
bind(v,'vosk_set_log_level',None,i)(-1)
model=bind(v,'vosk_model_new',ptr,char)(bytes(base/'vosk-model-small-vn-0.4'))
assert model
new=bind(v,'vosk_recognizer_new',ptr,ptr,c.c_float)
accept=bind(v,'vosk_recognizer_accept_waveform',i,ptr,char,i)
final=bind(v,'vosk_recognizer_final_result',char,ptr)
result=bind(v,'vosk_recognizer_result',char,ptr)
release=bind(v,'vosk_recognizer_free',None,ptr)
def recognize(data):
    rec=new(model,16000)
    assert rec
    words=[]
    try:
        bind(v,'vosk_recognizer_set_max_alternatives',None,ptr,i)(rec,3)
        def top(x):
            a=json.loads(x).get('alternatives',[])
            if a:words.append(a[0].get('text',''))
        for offset in range(44,len(data),3200):
            chunk=data[offset:offset+3200]
            rc=accept(rec,chunk,len(chunk))
            assert rc>=0
            if rc:top(result(rec))
        top(final(rec))
        return ' '.join(words)
    finally:release(rec)
def normalized(text):
    return re.sub(r'[^\w]+',' ',unicodedata.normalize('NFC',text).lower()).strip()
cases=json.loads(Path('tool/voice_eval/cases.json').read_text(encoding='utf8'))
rows=[]
texts={}
for x in cases:
    data=audio(x['transcript'])
    start=time.perf_counter()
    recognized=normalized(recognize(data))
    ms=round((time.perf_counter()-start)*1000)
    texts[x["id"]]=recognized
    names=[normalized(r['spoken_name']) for r in x['items'] if r.get('spoken_name')]
    rows.append([x['id'],hashlib.sha256(data).hexdigest(),round((len(data)-44)/32),ms,int(bool(recognized)),int(recognized==normalized(x['transcript'])),sum(n in recognized for n in names),len(names)])
    print(x['id'],rows[-1][2:],flush=True)
bind(v,'vosk_model_free',None,ptr)(model)
# For the local Dart parser only. This file contains synthetic test output exclusively.
(base/'public_synthetic.json').write_text(json.dumps(texts),encoding='utf8')
with (base/'synthetic_scores.csv').open('w',newline='',encoding='utf8') as fp:
    w=csv.writer(fp);w.writerow('id sha256 duration_ms decode_ms nonempty exact names_found names_expected'.split());w.writerows(rows)
print('Synthetic samples only:',len(rows),'matched',sum(x[5] for x in rows))
