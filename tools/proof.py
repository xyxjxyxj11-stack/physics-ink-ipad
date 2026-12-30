from reportlab.pdfgen import canvas
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfbase import pdfmetrics
from reportlab.lib.colors import HexColor
from pathlib import Path
import subprocess,os
os.chdir(Path(__file__).resolve().parents[1])
web='物理板书.swiftpm/Assets/Web/'
pdfmetrics.registerFont(TTFont('CN',web+'ZhiMangXing-Regular.ttf'))
pdfmetrics.registerFont(TTFont('Label',web+'AtkinsonHyperlegible-Regular.ttf'))
assert 'LibreBaskerville-Italic' in subprocess.check_output(['pdffonts','tmp/pdfs/preview.pdf'],text=True)
Path('output/pdf').mkdir(exist_ok=True,parents=True)
subprocess.run(['pdftoppm','-png','-singlefile','-scale-to','1760','tmp/pdfs/preview.pdf','tmp/pdfs/result'],check=True)
c=canvas.Canvas('output/pdf/书圣模拟器原位排版对照.pdf',pagesize=(1024,779),initialFontName='Label')
c.setAuthor('书圣模拟器');c.setTitle('书圣模拟器 · 原位排版对照')
def write(x,y,t,f,s,col):
 c.setFont(f,s);c.setFillColor(HexColor(col));c.drawString(x,779-y,t)
c.setFillColor(HexColor('#ECF2F1'));c.rect(0,0,1024,779,fill=1,stroke=0)
write(31,43,'书圣模拟器','CN',24,'#142D37');write(168,42,'/    原位排版测试','CN',18,'#49636D')
write(736,40,'PHYSICS     /     LIBRE BASKERVILLE  ITALIC','Label',12,'#006C61')
for n,(name,label,src) in enumerate([('01','模拟笔迹','tmp/lines/worksheet.png'),('02','本地识别与排版','tmp/pdfs/result.png')]):
 x=32+n*490
 c.setFillColor(HexColor('#FFFFFF'));c.rect(x,72,470,632,fill=1,stroke=0)
 write(x+22,107,name,'Label',15,'#087568')
 write(x+55,107,label,'CN',16,'#142D37')
 c.drawImage(src,x,76,width=470,height=470*790/630)
write(34,746,'中文使用志莽行。左侧为模拟样本，右侧为本机离线排版结果。','CN',18,'#3F5F67')
c.showPage();c.save()
subprocess.run(['pdftoppm','-png','-singlefile','-scale-to','1260','output/pdf/书圣模拟器原位排版对照.pdf','output/pdf/书圣模拟器原位排版对照'],check=True)
