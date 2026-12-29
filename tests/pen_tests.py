"""Draw original pen-path test fixtures into PDF using line, Bezier and arc operators.
These are simulated handwritten strokes, not photos of a person's notes."""
from pathlib import Path
from reportlab.pdfgen import canvas
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from glob import glob
import subprocess,random,math,os
ROOT=Path(__file__).resolve().parents[1]
os.chdir(ROOT)
pdfmetrics.registerFont(TTFont('CN',glob('/System/Library/AssetsV2/com_apple_MobileAsset_Font*/*.asset/AssetData/Xingkai.ttc')[0],subfontIndex=2))
pdfmetrics.registerFont(TTFont('Hand','/System/Library/Fonts/Supplemental/Bradley Hand Bold.ttf'))
paths={
 'v':[[[0,2],[4,13,6,24,9,28],[14,19,17,10,23,0]]],
 '0':[[[12,0],[0,2,-1,22,4,28],[12,36,20,20,19,9],[18,0,14,-1,10,0]]],
 '1':[[[0,8],[8,0],[6,30]]],
 '2':[[[0,7],[6,-5,22,-1,17,10],[14,17,5,25,0,30],[12,28,17,29,21,29]]],
 '3':[[[0,4],[16,-4,26,4,8,14],[30,12,14,37,0,26]]],
 '8':[[[15,0],[7,-4,-2,7,9,14],[28,26,6,35,2,26],[-1,19,8,16,14,12],[19,9,21,1,13,0]]],
 '9':[[[17,3],[7,-6,-5,12,4,16],[12,20,17,8,18,3],[17,12,15,25,9,30]]],
 '.':[[[1,28],[1,30]]], '-':[[[0,15],[22,14]]],
 '=':[[[0,10],[25,9]],[[0,20],[24,20]]], '+':[[[0,14],[23,13]],[[12,2],[11,26]]],
 's':[[[18,4],[5,-3,-2,9,11,14],[26,21,12,33,0,26]]],
 'a':[[[18,6],[7,-6,-4,22,2,26],[10,31,15,16,19,2],[16,12,14,24,19,28]]],
 'm':[[[2,4],[0,28],[4,7,18,-14,13,27],[19,7,29,-12,26,14],[25,22,24,29,30,27]]],
 'g':[[[20,3],[9,-5,-7,21,5,23],[13,24,17,10,20,0],[18,12,21,52,4,42],[-4,37,16,31,24,27]]],
 'E':[[[20,1],[3,2],[0,33],[20,32]],[[4,17],[15,16]]],
 'k':[[[4,1],[0,32]],[[18,10],[2,20],[18,32]]],
 'F':[[[1,31],[3,1],[20,0]],[[4,16],[16,15]]]
}
def glyph(c,s,x,y,k=1):
 c.saveState();c.translate(x,y);c.scale(k,-k);c.setLineWidth(2.1/k**0.45)
 for seq in paths[s]:
  p=c.beginPath()
  for j,seg in enumerate(seq):
   coords=[n+random.uniform(-0.58,0.58) for n in seg]
   (p.moveTo if j==0 else p.lineTo if len(seg)==2 else p.curveTo)(*coords)
  c.drawPath(p)
 c.restoreState()
forms=[
[('v',0),('2',24,13,.62),('=',50),('v',90),('0',114,-19,.58),('2',117,13,.59),('+',148),('2',183),('a',210),('s',237)],
[('g',0),('=',42),('9',80),('.',105),('8',115),('1',141),('m',173),('s',212),('-',236,15,.59),('2',255,15,.6)],
[('E',0),('k',23,-18,.6),('=',49),('1',94,15,.76),('-',66,-1.6,1),('2',88,-24,.76),('m',127),('v',167),('2',193,13,.61)],
[('F',0),('=',40),('m',77),('a',112)],
[('v',0),('0',25,-19,.58),('=',57),('1',94),('2',112),('m',150),('s',190),('-',215,15,.59),('1',235,15,.6)],
[('v',0),('0',25,-19,.58)],
[('m',0),('s',41),('-',65,15,.59),('2',82,15,.6)]]
def paint(c,n,x,y,k):
 c.saveState();c.translate(x,y);c.scale(k,k);c.setLineCap(1);c.setLineJoin(1)
 c.setStrokeColorRGB(.075,.13,.25)
 for item in forms[n]:
  char,dx,*rest=item
  if n==2 and char=='-':
   c.setLineWidth(2);c.line(80,-13,115,-12);continue
  glyph(c,char,dx,rest[0] if rest else random.uniform(-1.1,1.1),rest[1] if rest else 1)
 c.restoreState()
def render(path,width,height,draw,px):
 fn=str(ROOT/'tmp/pdfs'/(path+'.pdf'))
 c=canvas.Canvas(fn,pagesize=(width,height));c.setTitle('Physics ink test / '+path);draw(c);c.showPage();c.save()
 subprocess.run(['pdftoppm','-png','-r',str(px),'-singlefile',fn,str(ROOT/'tmp/lines'/path)],check=True)
for i in range(len(forms)):
 random.seed(i+78);render('h%02d'%i,330,130,lambda c:paint(c,i,18,82,1),175)
def worksheet(c):
 c.setFillColorRGB(.1,.19,.28)
 c.setFont('CN',31);c.drawString(36,726,'匀加速直线运动')
 c.setFont('Hand',27);c.drawString(269,726,'Constant acceleration')
 c.setFont('CN',25);c.drawString(38,646,'初速度')
 c.setFont('Hand',25);c.drawString(142,648,'Initial velocity')
 paint(c,4,344,670,.84)
 paint(c,0,41,584,1.08)
 c.setFont('CN',26);c.drawString(40,460,'重力加速度')
 paint(c,1,199,485,.91)
 c.setFont('CN',26);c.drawString(42,364,'动能')
 c.setFont('Hand',28);c.drawString(117,364,'Kinetic energy')
 paint(c,2,43,267,1.08)
 c.setFont('CN',25);c.drawString(41,131,'牛顿第二定律')
 paint(c,3,230,157,1)
random.seed(42)
render('worksheet',630,790,worksheet,148)
