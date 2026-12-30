"""Draw the original practice handout with bundled fonts. Requires ReportLab.
The Swift companion packages and reopens this PDF with real local guides.
"""
from pathlib import Path
from io import BytesIO
from font_wrap import unpack
from reportlab.pdfgen.canvas import Canvas
from reportlab.pdfbase import pdfmetrics as fonts
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.lib.colors import HexColor

base=Path(__file__).resolve().parents[1]
out=base/'tmp/practice'
out.mkdir(exist_ok=True,parents=True)
for name, file in [('zh','MaShanZheng-Regular'),('title','ZhiMangXing-Regular'),
                   ('label','AtkinsonHyperlegible-Regular'),('number','IBMPlexMono-Regular'),
                   ('roman','LibreBaskerville-Regular'),('ital','LibreBaskerville-Italic')]:
    path=base/'物理板书.swiftpm/Assets/Web'/(file+'.ttf')
    source=str(path) if path.is_file() else BytesIO(unpack(path.with_suffix('.woff').read_bytes()))
    fonts.registerFont(TTFont(name,source))
W,H=1194,834
page=Canvas(str(out/'practice.pdf'),pagesize=(W,H),initialFontName='label',invariant=True)
page.setTitle('书圣模拟器 · 一页试写')
page.setAuthor('书圣模拟器')
pine='#14564C'
ink='#153237'
soft='#385F60'
rule='#C5D9D5'
mint='#F3F8F6'
warm='#AC5935'

def txt(x,y,s,n=20,f='zh',color=ink,right=False):
    widths=fonts.getFont(f).face.charWidths
    assert all(ord(c) in widths for c in s),(f,{c for c in s if ord(c) not in widths})
    page.setFont(f,n)
    page.setFillColor(HexColor(color))
    (page.drawRightString if right else page.drawString)(x,H-y,s)
    return fonts.stringWidth(s,f,n)

def line(x,y,u,v,width=1,color=rule):
    page.setStrokeColor(HexColor(color))
    page.setLineWidth(width)
    page.line(x,H-y,u,H-v)

def rect(x,y,w,h,color,r=0):
    page.setFillColor(HexColor(color))
    page.roundRect(x,H-y-h,w,h,r,stroke=0,fill=1)

def heading(x,y,index,label):
    txt(x,y-2,'%02d'%index,17,'number',warm)
    txt(x+40,y,label,26,'zh',pine)

def note(x,y,text):
    assert txt(x,y,text,19,'zh',soft)<493

def atom(x,y,a,z,symbol):
    txt(x+28,y-11,a,14,'label',ink,True)
    txt(x+28,y+7,z,14,'label',ink,True)
    return x+32+txt(x+32,y,symbol,23,'roman')

# Top left coordinates refer directly to the application's 52-point pitch.
rect(0,0,W,116,pine)
txt(55,73,'书圣模拟器',38,'title','#FFFFFF')
line(264,35,264,81,1,'#6A9C8F')
txt(292,56,'一页试写',27,'zh','#FFFFFF')
txt(293,84,'PENCIL   /   LOCAL GUIDES',13,'number','#C7E6DC')
txt(1140,54,'先开启中文或英文，沿浅色小框落笔。',22,'zh','#FFFFFF',True)
txt(1140,84,'停笔看排版，选原笔迹可以对照。',19,'zh','#D4E9E2',True)
line(597,147,597,724)
for top in (318,526):
    for left in (52,624):
        line(left,top,left+518,top)
for x,y,w in ((104,208,52),(676,208,208),(104,416,156),(676,416,104),(104,624,416)):
    rect(x-12,y-9,w+24,70,mint,8)

heading(52,170,1,'速度与角标')
txt(507,174,'v',36,'ital')
txt(533,154,'2',18,'roman')
txt(533,182,'0',18,'roman')
note(197,228,'先写左侧主字母，再补两个小框。')
note(197,257,'右上写指数，右下写下标。')
heading(624,170,2,'定积分')
txt(1000,173,'∫',40,'label')
txt(1027,149,'1',15,'roman')
txt(1027,179,'0',15,'roman')
txt(1047,171,'x',28,'ital')
txt(1067,154,'2',15,'roman')
txt(1090,171,'d',26,'roman')
txt(1108,171,'x',27,'ital')
note(922,228,'首格写积分和上下限。')
note(922,257,'末两格写微分和变量。')
heading(52,378,3,'分子与分母')
txt(448,363,'v',24,'ital')
txt(475,363,'+ 2',22,'roman')
line(443,371,529,371,1.5,ink)
txt(477,396,'2',22,'roman')
note(290,436,'上排写三项，每格一项。')
note(290,465,'下排中央写分母。')
heading(624,378,4,'化学式')
txt(1046,380,'H',30,'roman')
txt(1077,389,'2',17,'roman')
txt(1095,380,'O',30,'roman')
note(818,436,'两个元素各写一个主格。')
note(818,465,'原子数写在第一个格的右下角。')
heading(52,586,5,'核衰变')
x=atom(280,585,'238','92','U')
line(x+12,578,x+41,578,1.6,ink)
line(x+34,572,x+41,578,1.6,ink)
line(x+34,584,x+41,578,1.6,ink)
x=atom(x+47,585,'234','90','Th')
txt(x+11,584,'+',22,'roman')
assert atom(x+35,585,'4','2','He')<570
note(92,718,'左上写质量数，左下写原子序数。箭头和加号各占一格。')
heading(624,586,6,'自由书写')
txt(1134,585,'F = ma',27,'ital',pine,True)
line(665,675,1128,675)
note(665,718,'在这里写公式或中文。没有小框，照常自由写。')
line(52,752,1142,752)
txt(52,796,'写完可点单字校对。擦去部分笔画会保留原字，全部擦空后才能重写。',18,'zh',soft)
txt(1140,796,'PHYSICS INK      /      01',15,'number',pine,True)
page.showPage()
page.save()
print(out/'practice.pdf')
