import dataclasses,hashlib,io,json,pathlib,sys,unittest
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[2]/'supabase/proposals'))
import media_normalize_v01 as n
from PIL import Image,PngImagePlugin

def image(fmt='PNG',size=(20,10),mode='RGB',metadata=False):
    source=Image.new(mode,size,(30,70,100,128) if mode=='RGBA' else (30,70,100))
    out=io.BytesIO();args={}
    if metadata:
        if fmt=='PNG':
            text=PngImagePlugin.PngInfo();text.add_text('Comment','PRIVATE-GPS-NAME');text.add_text('XML:com.adobe.xmp','PRIVATE-XMP');args['pnginfo']=text
        else:
            exif=Image.Exif();exif[274]=6;exif[270]='PRIVATE-GPS-NAME';args['exif']=exif
    source.save(out,format=fmt,**args);source.close();return out.getvalue()

class NormalizeTests(unittest.TestCase):
    def test_existing_codec_capsule_checked(self):self.assertEqual(len(n.codec_check()),64)
    def test_png_reencoded_actual_jpeg_metadata_stripped(self):
        meta,data=n.normalize_bytes(image(metadata=True));self.assertEqual(meta['stored_bytes'],len(data));self.assertEqual(meta['content_sha256'],hashlib.sha256(data).hexdigest());self.assertNotIn(b'PRIVATE-',data)
        with Image.open(io.BytesIO(data)) as im:self.assertEqual(im.format,'JPEG');self.assertEqual(im.mode,'RGB');self.assertEqual(im.size,(20,10));self.assertEqual(len(im.getexif()),0)
    def test_orientation_is_applied_before_exif_removal(self):
        meta,data=n.normalize_bytes(image('JPEG',metadata=True));self.assertEqual((meta['width'],meta['height']),(10,20));self.assertNotIn(b'Exif',data);self.assertNotIn(b'PRIVATE-',data)
    def test_alpha_is_composited_on_proposed_white_background(self):
        meta,data=n.normalize_bytes(image(mode='RGBA'))
        with Image.open(io.BytesIO(data)) as im:self.assertEqual(im.mode,'RGB');self.assertGreater(im.getpixel((0,0))[0],100)
    def test_long_edge_bounded_and_no_upscale(self):
        meta,_=n.normalize_bytes(image(size=(2200,1100)));self.assertEqual((meta['width'],meta['height']),(2048,1024))
        meta,_=n.normalize_bytes(image(size=(2,1)));self.assertEqual((meta['width'],meta['height']),(2,1))
    def test_deterministic_for_exact_pinned_codec(self):
        source=image();self.assertEqual(n.normalize_bytes(source),n.normalize_bytes(source))
    def test_invalid_truncated_or_wrong_format_rejected_without_raw_error(self):
        for data in [b'',b'\xff\xd8\xff\xd9',image()[:25],image('GIF')]:
            with self.subTest(data_length=len(data)):
                with self.assertRaises(n.NormalizeFailure) as cm:n.normalize_bytes(data)
                self.assertEqual(str(cm.exception),'PRIVATE_PHOTO_NORMALIZATION_UNAVAILABLE')
    def test_decoded_pixel_cap_checked_before_load(self):
        with self.assertRaises(n.NormalizeFailure):n.normalize_bytes(image(size=(100,100)),dataclasses.replace(n.PhotoPolicy(),pixels=9999))
    def test_input_and_output_byte_caps(self):
        with self.assertRaises(n.NormalizeFailure):n.normalize_bytes(image(),dataclasses.replace(n.PhotoPolicy(),input_bytes=10))
        with self.assertRaises(n.NormalizeFailure):n.normalize_bytes(image(),dataclasses.replace(n.PhotoPolicy(),output_bytes=20))
    def test_animated_png_rejected(self):
        a=Image.new('RGB',(2,2),'red');b=Image.new('RGB',(2,2),'blue');out=io.BytesIO();a.save(out,format='PNG',save_all=True,append_images=[b],duration=100,loop=0);a.close();b.close()
        with self.assertRaises(n.NormalizeFailure):n.normalize_bytes(out.getvalue())
    def test_input_path_and_policy_widening_denied(self):
        for value in ['C:/private/user-photo.jpg',None,{}]:
            with self.assertRaises(n.NormalizeFailure):n.normalize_bytes(value)
        with self.assertRaises(n.NormalizeFailure):n.normalize_bytes(image(),dataclasses.replace(n.PhotoPolicy(),long_edge=4096))
    def test_marker_rejects_exif_comment_and_icc_segments(self):
        _,data=n.normalize_bytes(image())
        for marker in [0xe1,0xe2,0xed,0xfe]:
            with self.assertRaises(n.NormalizeFailure):n._jpeg_metadata_free(data[:2]+bytes([255,marker,0,4])+b'xx'+data[2:])
    def test_actual_isolated_child_decodes_without_auth_or_file_output(self):
        meta,data=n.normalize_in_worker(image('JPEG',metadata=True));self.assertEqual((meta['width'],meta['height']),(10,20));self.assertEqual(meta['normalizer_build_sha256'],n.codec_check());self.assertNotIn(b'Exif',data)
    def test_invalid_child_input_is_redacted(self):
        with self.assertRaises(n.NormalizeFailure) as cm:n.normalize_in_worker(b'PRIVATE-CORRUPT')
        self.assertNotIn('CORRUPT',str(cm.exception))

if __name__=='__main__':unittest.main()
