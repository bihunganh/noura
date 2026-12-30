"""Run from the root on Windows with python-barcode, ReportLab and Segoe UI."""
from pathlib import Path
import json,sys,html
d=Path('build/barcode8071')
sys.path.insert(0,str(d/'libs'))
import barcode
from decimal import Decimal,ROUND_HALF_UP
from reportlab.pdfgen.canvas import Canvas
from reportlab.lib.pagesizes import A4
from reportlab.pdfbase import pdfmetrics as fm
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.lib.colors import HexColor as hx
out=Path('output/pdf')
out.mkdir(exist_ok=True,parents=True)
for f,t in [('regular','segoeui'),('bold','segoeuib')]:
 fm.registerFont(TTFont(f,'C:/Windows/Fonts/'+t+'.ttf'))
rows=json.loads(Path('data/food_catalog/m6/retail_vn.json').read_text(encoding='utf8'))['products']
c=Canvas(str(out/'NOURA-100-EAN13.pdf'),pagesize=A4)
c.setTitle('NOURA • 100 mã thực phẩm')
W,H=A4
def txt(x,y,s,fs=11,fill='#102949',font='regular',right=False):
 c.setFont(font,fs);c.setFillColor(hx(fill))
 (c.drawRightString if right else c.drawString)(x,H-y,s)
def rect(x,y,w,h,bg,r=0):
 c.setFillColor(hx(bg));c.roundRect(x,H-y-h,w,h,r,fill=1,stroke=0)
for page in range(10):
 rect(0,0,W,H,'#EFF4FA')
 rect(0,0,W,92,'#122844')
 txt(28,29,'NOURA     /     MÃ VẠCH THỰC PHẨM',10,'#66EAC2','bold')
 txt(28,61,'Quét mã sản phẩm',22,'#FFFFFF','bold')
 txt(W-28,30,'EAN-13     •     %02d / 10'%(page+1),10,'#FFFFFF','bold',True)
 txt(W-28,62,'Thêm nhanh   →   Quét mã   →   Quét bằng camera',10,'#FFFFFF','regular',True)
 for q,r in enumerate(rows[page*10:page*10+10]):
  idx=page*10+q
  x=25+(q%2)*278;y=108+(q//2)*136
  rect(x,y,267,126,'#FFFFFF',12)
  name=r['name']
  fs=min(11,224/fm.stringWidth(name,'bold',1))
  assert fs>=8, (fs,name)
  txt(x+10,y+20,'%02d'%(idx+1),9,'#2355DD','bold')
  txt(x+35,y+20,name,fs,'#132942','bold')
  bars=barcode.get('ean13',r['code']).build()[0]
  assert len(bars)==95
  r['bars']=bars
  for i,bar in enumerate(bars):
   if bar=='1':rect(x+38.5+i*2,y+29,2,48,'#000000')
  s=r['code'];c.setFont('bold',11);c.setFillColor(hx('#091522'));c.drawCentredString(x+133.5,H-y-91,s)
  c.setStrokeColor(hx('#E3E9F4'));c.line(x+12,H-y-98,x+255,H-y-98)
  k=float(r['per100g']['kcal']);g=r.get('packGrams',100)
  txt(x+15,y+115,('Cả sản phẩm  •  %s g'%g) if 'packGrams'in r else 'Trên 100 g',9,'#3B556E')
  txt(x+252,y+115,('%g'%(Decimal(r['per100g']['kcal'])*g/100).quantize(Decimal('0.1'),rounding=ROUND_HALF_UP)).replace('.',',')+' kcal',10,'#1550CF','bold',True)
 txt(26,804,'Quét từng mã trong khung. Có thể nhập dãy số bên dưới nếu camera khó lấy nét.',10,'#153453','bold')
 txt(26,823,'Open Food Facts  •  ODbL 1.0     /     Tên đã Việt hóa. Đối chiếu đúng quy cách trên nhãn trước khi ghi bữa.',9,'#425979')
 c.showPage()
c.save()
print('PDF ok')
s="""<!doctype html><html lang="vi"><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1"><title>NOURA • Quét mã</title>
<style>*{box-sizing:border-box}body{margin:0;background:#0b1527;color:#f2f7ff;font:16px system-ui}main{width:min(90%,830px);margin:4vh auto}header,nav,.metrics{display:flex;align-items:center;justify-content:space-between;gap:12px}header{margin-bottom:24px;flex-wrap:wrap}b{font-size:22px;letter-spacing:.12em;color:#81f7cd}input,button,select{font:inherit;color:inherit;border:1px solid #385071;background:#15253e;padding:13px;border-radius:12px;min-width:0}button{cursor:pointer;font-weight:600}button:hover{background:#265bd0}select{flex:1;width:100%}section{background:white;color:#12233d;border-radius:22px;margin:20px 0;padding:24px;text-align:center}h1{margin:0;font-size:clamp(1.2rem,3vw,1.9rem)}svg{width:100%;max-height:39vh;margin:12px 0 0}#code{letter-spacing:.24em;font-weight:700;font-size:clamp(16px,3vw,28px)}.metrics{background:#eef4ff;color:#1a3c72;padding:14px 18px;border-radius:14px;margin-top:20px;font-weight:600}a{color:inherit}small{color:#b3c4de}footer{line-height:1.55}#count{white-space:nowrap}p{margin-bottom:8px}nav{flex-wrap:wrap}@media(max-width:560px){select{order:3;flex-basis:100%}input{width:100%}section{padding:14px}}</style>
<main><header><b>NOURA</b><input id=q type=search placeholder="Tìm tên hoặc mã vạch" aria-label="Tìm tên hoặc mã vạch"><span id=count></span></header>
<nav><button id=prev>← Trước</button><select id=list aria-label="Chọn sản phẩm"></select><button id=next>Tiếp →</button></nav>
<section id=panel><h1 id=name></h1><svg id=bars viewBox="0 0 119 34" shape-rendering="crispEdges" role=img aria-label="Mã EAN-13"></svg><div id=code></div><div class=metrics><span id=size></span><span id=kcal></span></div></section>
<footer><p>Mở <strong>Thêm nhanh → Quét mã → Quét bằng camera</strong> trên NOURA. Đưa mã vào giữa khung và giữ yên.</p><small><a id=src target=_blank rel=noopener>Open Food Facts</a> · <a href="https://opendatacommons.org/licenses/odbl/1-0/">ODbL 1.0</a> · Tên đã Việt hóa. Kiểm tra lại nhãn trước khi ghi bữa.</small></footer></main>
<script>
const rows=DATA;
const el=id=>document.getElementById(id),sel=el('list'),norm=s=>s.toLowerCase().normalize('NFD').replace(/[\\u0300-\\u036f]/g,'').replace(/đ/g,'d');
let hits=[];
function draw(){
const r=hits[sel.selectedIndex];
el('panel').hidden=!r;el('src').hidden=!r;el('count').textContent=r?(sel.selectedIndex+1)+' / '+hits.length:'Không tìm thấy';
if(!r)return;
el('name').textContent=r.name;el('code').textContent=r.code;el('src').href='https://world.openfoodfacts.org/product/'+r.code;
el('bars').innerHTML=Array.from(r.bars,(c,i)=>c==='1'?'<rect x="'+(i+12)+'" y="2" width="1" height="31" fill="black"/>':'').join('');
el('size').textContent=r.packGrams?'Cả sản phẩm · '+r.packGrams+' g':'Trên 100 g';
el('kcal').textContent=(Number(r.per100g.kcal)*(r.packGrams||100)/100).toLocaleString('vi-VN',{maximumFractionDigits:1})+' kcal';}
function filter(){const term=norm(el('q').value.trim());hits=rows.filter(r=>norm(r.name+' '+r.code).includes(term));sel.replaceChildren(...hits.map((r,i)=>new Option(r.name,i)));draw()}
function move(n){if(!hits.length)return;sel.selectedIndex=(sel.selectedIndex+hits.length+n)%hits.length;draw()}
el('q').oninput=filter;sel.onchange=draw;el('prev').onclick=()=>move(-1);el('next').onclick=()=>move(1);
document.onkeydown=e=>{if(e.target===el('q')||e.target===sel)return;if(e.key==='ArrowRight')move(1);if(e.key==='ArrowLeft')move(-1)}; filter()
</script></html>"""
Path('output/NOURA-Scan.html').write_text(s.replace('DATA',json.dumps(rows,ensure_ascii=False).replace('<','\\u003c')),encoding='utf8')
