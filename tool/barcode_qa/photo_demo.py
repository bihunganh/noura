"""Build standalone HTML with embedded product photos and EAN-13 bars."""
import base64
import json
from pathlib import Path
import sys
sys.path.insert(0, 'build/barcode8071/libs')
import barcode

root = Path('data/food_catalog/m6')
rows = json.loads((root/'retail_vn.json').read_bytes())['products']
index = json.loads((root/'retail_photos.json').read_bytes())
template = Path('output/NOURA-Scan.html').read_text(encoding='utf8')
for row, art in zip(rows, index, strict=True):
    assert row['code'] == art['code'] and row['name'] == art['name']
    row['bars'] = barcode.get('ean13', row['code']).build()[0]
    row['img'] = 'data:image/webp;base64,' + base64.b64encode(
        Path(art['asset']).read_bytes()).decode('ascii')
    row['credit'] = art['author']
    row['source'] = art['source']
    row['match'] = art['match']

before, script = template.split('const rows=', 1)
before = before.replace('<h1 id=name></h1>', '''
<div style="display:flex;align-items:center;justify-content:center;gap:16px">
<img id=product width=100 height=100 style="object-fit:contain;border-radius:16px" alt="">
<div><h1 id=name style="margin:0"></h1>
<a id=photoSource target=_blank rel=noopener style="font-size:13px;color:#496585"></a></div></div>''')
script = script[script.index(';\nconst el='):]
script = script.replace("if(!r)return;", """if(!r)return;
el('product').src=r.img;
el('photoSource').textContent=(r.match==='ean'?'Ảnh · ':'Ảnh minh họa · ')+r.credit;
el('photoSource').href=r.source;""")
payload = json.dumps(rows, ensure_ascii=False).replace('<', '\\u003c')
Path('output/NOURA-Scan-Photos.html').write_text(
    before + 'const rows=' + payload + script, encoding='utf8')
