from pathlib import Path
from reportlab.pdfgen import canvas
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfbase import pdfmetrics
from reportlab.lib.colors import HexColor
from glob import glob
import os
base=Path(__file__).resolve().parents[1]
root='/System/Library/Fonts/'
F={
'ui':('Avenir Next.ttc',5),'label':('Avenir Next.ttc',2),'cn':('STHeiti Light.ttc',1),
'brush':(glob('/System/Library/AssetsV2/com_apple_MobileAsset_Font*/*.asset/AssetData/Xingkai.ttc')[0],2),
'A':('Supplemental/Baskerville.ttc',2),'B':('Supplemental/Bradley Hand Bold.ttf',0),
'C':('Avenir Next.ttc',5),'D':('Supplemental/Georgia.ttf',0),
'E':('Noteworthy.ttc',0),'F':('Supplemental/SnellRoundhand.ttc',1),
'math':('Supplemental/Times New Roman Italic.ttf',0),'fig':('Supplemental/Times New Roman.ttf',0)}
for key,(loc,n) in F.items():
 pdfmetrics.registerFont(TTFont(key,os.path.join(root,loc),subfontIndex=n))
rows=[('A','Baskerville Italic','古典斜体',32),('B','Bradley Hand Bold','手写板书',29),('C','Avenir Next Medium','清晰投屏',26),('D','Georgia','教材正文',27),('E','Noteworthy Light','轻松手记',29),('F','Snell Roundhand Bold','连笔标题',34)]
W,H=800,936
path=base/'output/pdf/英文选字.pdf'
c=canvas.Canvas(str(path),pagesize=(W,H))
c.setTitle('物理板书  ·  六款英文字体对照')
c.setAuthor('Physics Ink')
paper='#FFFEFA'; ink='#172C36'; sub='#46616B'; primary='#007365'; line='#CCDAD7'; red='#A64123'
def draw(x,y,s,face,sz,color=ink,align='left'):
 c.setFillColor(HexColor(color));c.setFont(face,sz)
 width=pdfmetrics.stringWidth(s,face,sz)
 if align=='right': x-=width
 c.drawString(x,H-y,s)
 assert x>=0 and x+width<=W-2,(s,x,x+width)
 return x+width
def rule(y,col=line,weight=0.8):
 c.setStrokeColor(HexColor(col));c.setLineWidth(weight);c.line(36,H-y,W-36,H-y)
c.setFillColor(HexColor(paper));c.rect(0,0,W,H,fill=1,stroke=0)
draw(36,40,'IAL PHYSICS    /    LETTERING', 'label',13,primary)
draw(764,40,'01 — 06', 'ui',14,primary,'right')
draw(35,91,'物理板书用哪款英文？','cn',34)
draw(763,90,'留意 I、v、y 和 g 的写法','cn',15,sub,'right')
rule(115,primary,1.3)
for i,(f,name,desc,size) in enumerate(rows):
 y=115+i*113
 draw(36,y+39,f,'label',24,primary)
 draw(82,y+36,name,'label',15,sub)
 draw(764,y+36,desc,'cn',15,sub,'right')
 draw(80,y+82,'初速度与动能','brush',27)
 end=draw(267,y+82,'Initial velocity and kinetic energy',f,size)
 assert end<764,(f,end)
 rule(y+113,primary if i==5 else line,1.2 if i==5 else .72)
draw(36,841,'公式单独排版','cn',18,primary)
def formula(x,y,tups):
 for j,s,sz,dy in tups:
  z=draw(x,y+dy,s,j,sz)
  if dy != 6: x=z
 return x
formula(220,845,[('math','v',29,0),('fig','2',17,-11),('fig',' = ',27,0),('math','v',29,0),('fig','0',17,6),('fig','2',17,-11),('fig',' + 2',27,0),('math','as',29,0)])
formula(505,845,[('math','g',28,0),('fig',' = 9.81 m s',26,0),('fig','−2',17,-11)])
draw(36,898,'中文暂用系统行楷做搭配示意。选英文字体不影响公式中的变量和角标。','cn',15,sub)
c.showPage();c.save()
