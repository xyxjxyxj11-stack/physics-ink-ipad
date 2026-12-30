"""Two original, optional classroom sheets. Run before:
zsh tests/document-export.zsh --pair
The test creates and reopens an editable pair using the real application's
batch importer, formula guides, editable formula objects and backup writer.
The PDFs have no stored handwriting, third party exam material or answers.
"""
from pathlib import Path
from io import BytesIO
from reportlab.pdfgen.canvas import Canvas
from reportlab.lib.colors import HexColor
from reportlab.pdfbase import pdfmetrics as fonts
from reportlab.pdfbase.ttfonts import TTFont
from font_wrap import unpack

base = Path(__file__).resolve().parents[1]
web = base / '物理板书.swiftpm/Assets/Web'
dest = base / 'tmp/exam-pair'
dest.mkdir(parents=True, exist_ok=True)
for key, name in [
    ('zh','MaShanZheng-Regular'), ('display','ZhiMangXing-Regular'),
    ('sans','AtkinsonHyperlegible-Regular'), ('num','IBMPlexMono-Regular'),
    ('math','LibreBaskerville-Italic'), ('type','LibreBaskerville-Regular')
]:
    path = web / (name+'.ttf')
    font = str(path) if path.exists() else BytesIO(unpack(path.with_suffix('.woff').read_bytes()))
    fonts.registerFont(TTFont(key, font))

W, H = 1194, 834
pine, ink, muted = '#11594F', '#152E35', '#476666'
rule, pale, rust = '#BED4CC', '#F2F8F5', '#A24725'
def label(x, y, text, size=21, face='zh', color=ink, right=False):
    absent = {c for c in text if ord(c) not in fonts.getFont(face).face.charWidths}
    assert not absent, (face,absent)
    p.setFont(face, size)
    p.setFillColor(HexColor(color))
    width = fonts.stringWidth(text,face,size)
    assert 0 < x - (width if right else 0) < W and x + (0 if right else width) <= W, text
    (p.drawRightString if right else p.drawString)(x,H-y,text)
    return x+width

def line(x,y,u,v,c=rule,w=1):
    p.setStrokeColor(HexColor(c))
    p.setLineWidth(w)
    p.line(x,H-y,u,H-v)

def flow(x,y,pieces):
    for face,text in pieces:
        x=label(x,y,text,21 if face=='zh' else 19,face)
    assert x<1149, x

def corners(x,y,w,h,c=rule):
    for a,d in [(x,1),(x+w,-1)]:
        for b,e in [(y,1),(y+h,-1)]:
            line(a,b,a+10*d,b,c,1.5)
            line(a,b,a,b+10*e,c,1.5)

def header(index, title, topic, unit):
    p.setTitle(title + ' · 书圣模拟器')
    p.setAuthor('书圣模拟器')
    p.bookmarkPage('exercise')
    p.addOutlineEntry(title,'exercise')
    line(48,26,1146,26,pine,2)
    label(48,63,index,17,'num',rust)
    start=label(94,77,title,45,'display',pine)
    label(start+24,74,topic,23,'math',muted)
    label(1146,63,unit+'    /    PHYSICS',17,'num',pine,True)
    line(48,143,1146,143)
    label(48,178,'01',15,'num',rust)
    label(92,180,'手写分式',24,'zh',pine)
    label(636,178,'02',15,'num',rust)
    label(680,180,'插入公式',24,'zh',pine)
    line(598,161,598,484)
    corners(672,209,438,207)
    line(48,497,1146,497)
    label(48,535,'03',15,'num',rust)
    label(92,537,'代入数据，写出计算过程。',24,'zh',pine)
    label(1146,536,'结果保留三位有效数字，写出适用的单位。',18,'zh',muted,True)
    line(48,773,1146,773,pine,1.3)
    label(48,805,'书圣模拟器',24,'display',pine)
    label(191,804,'PHYSICS INK    /    '+index,13,'num',muted)
    label(749,805,'试写卷',17,'zh',muted)
    label(821,805,'姓名',17,'zh',muted)
    line(866,809,996,809)
    label(1014,805,'日期',17,'zh',muted)
    line(1059,809,1146,809)

def work(parts):
    for n,(zh,en) in enumerate(parts):
        x=48+n*374
        p.setFillColor(HexColor(pale))
        p.rect(x,H-597,350,37,fill=1,stroke=0)
        label(x+12,586,zh,20,'zh',ink)
        label(x+338,585,en,15,'math',muted,True)
        for y in (648,699,750):
            line(x,y,x+350,y,rule,.75)

def symbol(x,y,letter):
    label(x,y+11,letter,34,'math',ink)
    label(x+39,y+10,'=',29,'type',ink)

def note(x,y,rank,txt):
    label(x,y,rank,16,'num',rust)
    label(x+33,y,txt,20,'zh',muted)

for index, topic in enumerate(['杨氏模量','圆周运动'],1):
    file=dest/('0%d-%s.pdf'%(index,topic))
    p=Canvas(str(file),pagesize=(W,H),initialFontName='sans',pageCompression=1,invariant=True)
    if index==1:
        header('01',topic,'Young modulus','U1')
        flow(48,118,[('zh','金属丝原长 '),('sans','2.00 m'),('zh','，横截面积 '),('sans','0.400 mm²'),
                     ('zh','。在线性弹性范围内，施加 '),('sans','40.0 N'),('zh',' 的拉力，金属丝伸长了 '),
                     ('sans','1.00 mm'),('zh','。')])
        label(551,178,'复合分式   /   两列四行',17,'zh',muted,True)
        label(1146,178,'应力除以应变',17,'zh',muted,True)
        symbol(122,312,'E')
        corners(205,205,110,214)
        for n,t in enumerate(['拉力','横截面积','伸长量','原长']):
            note(354,241+n*52,str(n+1),t)
        label(90,465,'从上往下写。原长的下标写在字母右下角。',19,'zh',muted)
        label(682,465,'在公式库搜“杨氏模量”，比较两种写法。',19,'zh',muted)
        work([('拉应力','Stress'),('拉应变','Strain'),('杨氏模量','Young modulus')])
    else:
        header('02','匀速圆周运动','Circular motion','U4')
        flow(48,118,[('zh','一个质量为 '),('sans','0.250 kg'),('zh',' 的小球沿半径为 '),('sans','0.800 m'),
                     ('zh',' 的水平圆周做匀速圆周运动。小球每转一周用时 '),('sans','2.00 s'),('zh','。')])
        label(551,178,'两行分式   /   用线速度表示',17,'zh',muted,True)
        label(1146,178,'用周期表示向心力',17,'zh',muted,True)
        # The first guide has one column, the second has two.
        for y,cols,letter,title in [(208,1,'a','向心加速度'),(364,2,'F','向心力')]:
            symbol(122,y+52,letter)
            corners(205,y-3,cols*52+6,110)
            label(354,y+45,title,22,'zh',ink)
            label(354,y+76,'平方写在右上角。',18,'zh',muted)
        label(684,465,'在公式库搜“向心力”，选带周期的式子。',19,'zh',muted)
        work([('线速度大小','Speed'),('向心加速度','Centripetal acceleration'),('向心力','Centripetal force')])
    p.showPage()
    p.save()
    print(file.name,file.stat().st_size)
