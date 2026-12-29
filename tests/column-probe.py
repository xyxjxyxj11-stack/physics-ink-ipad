"""Generate local CJK glyph masks for the end-to-end column tests. No user data."""
from pathlib import Path
import subprocess,json
from reportlab.pdfgen import canvas
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfbase import pdfmetrics

base=Path(__file__).resolve().parents[1]
out=base/'tmp/column'
out.mkdir(exist_ok=True,parents=True)
def optional(filename):
    return next(Path('/System/Library/AssetsV2').glob(f'com_apple_MobileAsset_Font*/*.asset/AssetData/{filename}'),None)
faces=[
    ('Hei',Path('/System/Library/Fonts/STHeiti Light.ttc'),1),
    ('Kai',optional('Kaiti.ttc'),0),
    ('Xing',optional('Xingkai.ttc'),2),
    ('Zhi',base/'物理板书.swiftpm/Assets/Web/ZhiMangXing-Regular.ttf',0)
]
text='物理加速度动量守恒能重力电场热学'
pdf=out/'glyphs.pdf'
c=canvas.Canvas(str(pdf),pagesize=(136,136),invariant=True)
available=[]
for name,font,index in faces:
    if not font or not font.is_file():continue
    f=TTFont(name,str(font),subfontIndex=index)
    if not all(ord(ch) in f.face.charWidths for ch in text):continue
    pdfmetrics.registerFont(f)
    for ch in text:
        c.setFont(name,96)
        c.setFillColorRGB(.05,.10,.18)
        c.drawString(20,33,ch)
        c.showPage()
    available.append(name)
c.save()
assert available
subprocess.run(['pdftoppm','-png','-r','72',str(pdf),str(out/'glyph')],check=True)
(out/'characters.json').write_text(json.dumps(dict(faces=available,text=text),ensure_ascii=False))
print('Generated',len(available),'local font sets:',available)
