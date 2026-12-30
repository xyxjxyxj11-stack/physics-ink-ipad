"""Create the two-page type specimen from the app's actual PDF exports.
Run zsh tools/science-board-probe.zsh --fonts first. Needs ReportLab and Poppler.
"""
import json
import subprocess as sp
from pathlib import Path
from reportlab.pdfgen import canvas
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfbase import pdfmetrics
from reportlab.lib.colors import HexColor

BASE = Path(__file__).resolve().parents[1]
ASSETS = BASE/'物理板书.swiftpm/Assets'
PROOFS = BASE/'tmp/font-proof'
OUT = BASE/'output/pdf'
OUT.mkdir(exist_ok=True, parents=True)
rows = {value['code']: (value, Path(key).stem) for key, value in
        json.loads((BASE/'tools/font_inventory.json').read_text())['fonts'].items() if 'code' in value}
assert sorted(rows) == list('ABCDEFGHIJKL')
for tag, name in [('ui','AtkinsonHyperlegible-Regular'),('mono','IBMPlexMono-Regular'),
                  ('cn','ZhiMangXing-Regular'),('italic','LibreBaskerville-Italic')]:
    pdfmetrics.registerFont(TTFont(tag, str(ASSETS/'Web'/(name+'.ttf'))))


def faces(file):
    lines = sp.check_output(['pdffonts',file], text=True).splitlines()[2:]
    return {line.split()[0].split('+')[-1] for line in lines if line.strip()}


def strip(letter, second):
    source = PROOFS/('font-'+letter+'.pdf')
    file = PROOFS/(letter+('-detail' if second else '-sample'))
    requested = rows[letter][1]
    if letter == 'C':
        requested = 'CormorantGaramond-Italic'
    assert faces(source)=={requested,'KaTeX_Main-Regular','KaTeX_Math-Italic','ZhiMangXing-Regular'}, source
    scale = 3
    x, y, width, height = 22, (201 if second else 46), 1146, (100 if second else 88)
    sp.run(['pdftoppm','-f','1','-l','1','-singlefile','-png','-r',str(72*scale),
            '-x',str(x*scale),'-y',str(y*scale),'-W',str(width*scale),'-H',str(height*scale),
            source,file], check=True)
    return str(file.with_suffix('.png')), width, height


def create():
    assert not faces(PROOFS/'personal.pdf'), 'Unexpected embedded personal typeface'
    file=OUT/'英文选字.pdf'
    w,h=1110,1430
    c=canvas.Canvas(str(file), pagesize=(w,h), initialFontName='ui', pageCompression=1)
    c.setTitle('书圣模拟器 · 十二款英文字体')
    c.setAuthor('Physics Ink')
    c.setSubject('Classical italics, book faces and handwriting. Actual app exports.')
    dark='#123637'
    teal='#086557'
    quiet='#516F6B'
    hairline='#DBE7E3'
    def text(x,y,t,face='ui',size=18,colour=dark,right=False):
        c.setFont(face,size)
        c.setFillColor(HexColor(colour))
        assert pdfmetrics.stringWidth(t,face,size) <= (x if right else w-x)
        (c.drawRightString if right else c.drawString)(x,h-y,t)
    def line(x,y,x2,y2,color=hairline,width=1):
        c.setLineWidth(width)
        c.setStrokeColor(HexColor(color))
        c.line(x,h-y,x2,h-y2)
    sections=[('古典斜体','CLASSICAL ITALICS'),('正体与等宽','BOOK & MONO'),('手写与花体','HANDWRITING & SCRIPT')]
    for detail in (False, True):
        text(40,48,'PHYSICS INK     /     TYPE SPECIMEN','mono',15,teal)
        text(w-40,48,'02    /    02' if detail else '01    /    02','mono',15,teal,True)
        text(38,109,'易混字形对照' if detail else '英文字体对照','cn',51)
        text(w-40,101,'LETTERFORMS     /     I l 1     O 0     g j y' if detail else
             '12 STYLES      /      SIL OPEN FONT LICENSE','mono',15,quiet,True)
        line(40,132,w-40,132,teal,2)
        for group,(zh,en) in enumerate(sections):
            y=148+group*403
            text(40,y+26,zh,'cn',27,teal)
            text(327,y+23,'LONGHAND' if detail else 'PHRASE','mono',15,quiet)
            if detail:
                text(786,y+23,'LETTER & NUMBER','mono',15,quiet)
            else:
                text(669,y+23,'GRID','mono',15,quiet)
                text(907,y+23,'FIXED','mono',15,quiet)
            for i in range(4):
                letter='ABCDEFGHIJKL'[group*4+i]
                meta=rows[letter][0]
                mid=y+84+i*86
                line(40,mid-43,w-40,mid-43)
                text(43,mid+9,letter,'italic',29,teal)
                size=min(19,218*18/pdfmetrics.stringWidth(meta['title'],'ui',18))
                text(90,mid-3,meta['title'],'ui',size)
                text(88,mid+23,meta['hint'],'cn',21,quiet)
                if letter=='A':
                    text(188,mid+22,'DEFAULT','mono',12,teal)
                img,ww,hh=strip(letter,detail)
                k=746/ww
                c.drawImage(img,322,h-mid-hh*k/2,ww*k,hh*k)
                if not detail:
                    left=322+530*k
                    unit=60*k
                    for j in range(6):
                        line(left+unit*j,mid-unit/2,left+unit*j,mid+unit/2,'#C7DAD3',0.9)
                    for j in [-1,1]:
                        line(left,mid+j*unit/2,left+5*unit,mid+j*unit/2,'#C7DAD3',0.9)
        line(40,h-65,w-40,h-65,teal,1.5)
        text(40,h-27,'书圣模拟器','cn',26,teal)
        text(w-40,h-30,'ACTUAL APP EXPORTS     /     OFFLINE','mono',14,quiet,True)
        c.showPage()
    c.save()
    assert faces(file) <= {'AtkinsonHyperlegible-Regular','IBMPlexMono-Regular',
                           'ZhiMangXing-Regular','LibreBaskerville-Italic'},faces(file)
    for num,label in [(1,'英文选字'),(2,'英文易混字形')]:
        sp.run(['pdftoppm','-f',str(num),'-l',str(num),'-singlefile','-png','-scale-to-x','1480',
                '-scale-to-y','-1',file,OUT/label], check=True)
    print('12 actual English exports, two sheets, zero embedded private fonts.')


if __name__=='__main__':
    create()
