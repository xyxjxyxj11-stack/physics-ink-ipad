"""Pack native PencilKit PDF crops as a standalone offline comparison.
First run zsh tools/board-grid-probe.zsh --regular --proof.
Also run zsh tools/science-board-probe.zsh --proof and repeat with --lasso and --local, separately.
Run python3 tests/ui-layout.py for native captures. Generate the handout with
python3 tools/practice.py and capture it with python3 tests/ui-layout.py --practice.
Requires pdftoppm.
"""
from pathlib import Path
import base64
import json
import struct
import subprocess

ROOT = Path(__file__).resolve().parents[1]
labels = [
    ('symbols', '横写和角标', '主字母、上标、下标各占一个位置，下一格的字母独立排版。', 82, 82),
    ('vertical', '竖写', '从上到下写 F、等号、m 和 a，四个符号仍然排在同一列。', 60, 180),
    ('colors', '换色和标记', '蓝色的 v、绿色的 0 和红色的 2 分别保留颜色。黄色记号笔不参与识别。', 80, 86),
    ('partial', '擦掉一部分', '局部擦掉 v 的左侧笔画后，原来的 v 和两个角标仍保持完整。', 80, 86),
    ('removed', '只擦上标', '擦掉上标 2 的全部原笔画后，只留下原位置的 v 和下标 0。', 80, 86),
    ('marker', '只留记号笔', '移除书写笔迹后，纸面只保留黄色标记。', 80, 86),
]
science = [
    ('science','积分','∫ 的右上写上限 1，右下写下限 0。下一格给 x 加平方，最后两格分开写 d 和 x。',34,28,244,100),
    ('science','微分和偏微分','上行是 dx，下行是 ∂x。微分符号和变量各占一格，排版后靠近。',34,446,140,188),
    ('science','化学式','H 右下角的 2 表示原子个数，O 在相邻主格里。元素符号用正体。',34,238,140,96),
    ('science','核衰变','元素左侧上格写质量数，下格写原子序数。U、Th 和 He 各占一个元素格。',32,338,456,104),
    ('science-lasso','套索移动后','向右移动两格、向下移动一格。拖动后，积分号、上下限、变量和微分保持原配色。',135,82,252,86),
]
scenes=[]
local=[('local','题纸混写','左边在局部小框里写积分和角标，右边直接在题纸上自由写。打开格线只会标出左边的模板。',32,44,692,203)]
fractions=[('fraction','复合分式','左边从上到下写 F、A、ΔL、L₀。右边写向心力和向心加速度。写齐后分子、分母居中，0 和 2 跟随对应的字母。',32,32,352,246)]
for name,title,caption,x,y,*size in science + labels + local + fractions:
    item = dict(title=title,caption=caption,x=x,y=y)
    if name=='local':
        item['guides']=[[52-x,52-y,208,52],[52-x,156-y,52,52]]
    for side in ('raw','clean'):
        if size:
            pdf = ROOT/'tmp/science-proof'/(name+'-'+side+'.pdf')
            png = subprocess.check_output(['pdftoppm','-f','1','-l','1','-singlefile','-r','216',
                '-x',str(x*3),'-y',str(y*3),'-W',str(size[0]*3),'-H',str(size[1]*3),'-png',pdf])
        else:
            png = (ROOT/'tmp/grid-proof'/(name+'-'+side+'.png')).read_bytes()
        assert png[:8]==b'\x89PNG\r\n\x1a\n'
        w,h = struct.unpack('>II',png[16:24])
        if side=='raw':
            item.update(w=w//3,h=h//3)
        assert (w,h)==(item['w']*3,item['h']*3)
        assert not size or size==[item['w'],item['h']]
        item[side] = 'data:image/png;base64,'+base64.b64encode(png).decode('ascii')
    scenes.append(item)
screens=[]
for filename,title,caption in [
    ('board-1194','字体入口','底部直接选中文字体或英文字体。窄分屏下点「字体」。右上角「⋯」也可以进入。'),
    ('choices-font-中文字体','中文字体','点样字切换。中文默认志莽行，切换时保留英文、公式和原笔迹。'),
    ('choices-font-英文字体','英文字体','在顶部切换语言。英文字体分三组，每组四款。'),
    ('choices-width-pen','笔画与字重','再点已选中的书写笔。上面控制下一笔的粗细，下面更新中英文排版字重。'),
    ('choices-width-eraser','橡皮大小','点橡皮，再点一次选择大小。擦小角标时可以先双指放大纸面。'),
    ('choices-width-marker','记号笔粗细','再点已选中的记号笔，选择粗细。记号笔不参与文字识别。'),
    ('practice-blank','一页试写','点「更多 → 添加一页试写」。左上写主字母 v，再把 0 写进右下小格、2 写进右上小格。'),
    ('practice-filled','试写结果','同一页练习上下标、定积分、分数、水分子和核衰变。右下直接自由写 F = ma，可以点原笔迹查看。'),
    ('english-integral','英文和 ∫','点开顶部方格按钮，勾选英文和 ∫，再点纸上的一格。只有选中的格子显示积分号和上下限。'),
    ('expanded','展开开关','中文、英文、公式和 ∫ 可以组合。再点一次方格按钮即可收起这一排。'),
    ('science-guides','落笔前','浅色框提示下笔的位置。空着的格子不会生成公式，格线和提示不会导出。'),
    ('science','排版后','同一页写积分、角标、化学式、核衰变、微分和偏微分。'),
    ('choices-integral','积分模板','选好被积式格数和微分变量，点选起点，再在纸面落笔。'),
    ('choices-decay','衰变模板','左上质量数，左下原子序数。反应箭头和加号也有各自的位置。'),
    ('science-lasso','套索','套索模式先露出原笔迹。圈选后拖动，完成时恢复排版。'),
    ('pdf-thumbnails','缩略图','从左侧浏览整份 PDF。没有文字层的扫描页也可以按图翻页。'),
    ('pdf-chapters','章节','沿 PDF 自带的目录跳转。没有目录时不会猜测章节。'),
    ('pdf-paragraphs','段落','本机读取当前页的文字层。点一段回到它在题纸上的位置。'),
    ('pdf-focus','定位原文','选择段落后定位到原文，手写批注随纸面一起缩放。'),
    ('board-1194','横屏','书写、记号笔、选色、橡皮和套索集中在工具栏。'),
    ('portrait','竖屏','竖屏新建的空白页会使用竖版纸张。已经写过的纸张保持原方向。'),
    ('switches-320','窄分屏','极窄分屏中四个开关保持同排。用双指放大纸面，可以继续按格书写。'),
    ('pdf-narrow','窄屏 PDF','窄屏时侧栏浮在页面上方，选好位置就收起。'),
    ('blank','新建页','第一笔前可设置格距，也可以切换到无格模式写分式。'),
    ('choices-fonts-A','古典斜体','在底部「英文字体」点选 A 至 D。默认使用 Libre Baskerville Italic。'),
    ('choices-fonts-G','正体与等宽','E 至 H 适合正文与逐格书写。G 便于区分大写 I、小写 l、数字 1 和 0。'),
    ('choices-fonts-K','手写与花体','I、J 有手写感。K、L 在无格英文词里更连贯。更换英文不改变数学公式和中文。'),
    ('choices-chinese','中文选字','志莽行、龙藏体、马善政楷书和流江毛笔草体可免费离线切换。'),
    ('choices-fraction','分数模板','上半格写分子，下半格写分母。写齐后两边居中，分数线和插入公式一样按内容定长。'),
    ('choices-summation','求和模板','中间写求和号，上框写上限，下框写下限。'),
    ('choices-condition','反应条件','上半格写条件，下半格写反应箭头。'),
    ('structure-grid','结构提示','看浅色线落笔。提示不进入识别图像和 PDF。'),
    ('structure-typeset','结构排版','同一张纸上使用分式、根号、向量、导数、求和、极限和反应条件。'),
    ('english-letters','一格一字','默认按落笔的格子逐字排版。单独打开英文，辅助线提示大小写高度。'),
    ('english-words','自然词距','同色英文空一格分词，空两格保留间距。字号和字体可以跟着整词排版。'),
    ('english-edit','改一个字母','点排版后的字母进行纠正，仍关联到原来那一个格。'),
    ('han-grid','中文田字格','只开中文时增加浅色田字格。在方格设置中可以单独关闭辅助线。'),
    ('pdf-guide','题纸放格','在答题区放一个积分模板，其余区域保持无格。右边已经写好的 x² 仍在原处。'),
    ('pdf-local','题纸作答','同一页的左侧按模板识别，右侧自由书写。PDF 原题没有参与笔迹识别。'),
    ('choices-search','全文搜索','在本机查找章节与段落，点结果跳到题纸原文。没有文字层的扫描页可以按需识别。'),
    ('choices-pdf-range','选页导出','输入 PDF 页码，可以只发相关题目。支持多个页码和连续范围，重复的页只导出一次。'),
    ('choices-insert','插入公式','点工具栏的函数图标。常用分式排在前面，还能按名称、单元、公式和符号查找。'),
    ('choices-inspector','改公式','用手指点已插入的公式，可以调大小、换颜色、移动、更换或复制 LaTeX。'),
    ('insert-paper','公式上纸','选好后点空白处放置。每条公式独立保存，手写笔迹保留在原处。'),
    ('choices-stackedFraction','两行分式','第一行写分子，第二行写分母。v 的右上角写 2。'),
    ('choices-compoundFraction','四行分式','在复合分式里写应力和应变。每个字母一格，末行 L 右下角写 0。'),
    ('fraction-guides','分式格位','用浅色短线分隔小分式，正中长线分开分子和分母。'),
    ('choices-exam-batch','批量导卷','勾选要导入的试卷，点「调整顺序」可以拖动。相同内容默认只选一份，打不开的文件会标明原因。'),
    ('exam-loaded','导入后','导入后打开第一份试卷。点底部页码，按试卷名切换或跳到本卷指定页。'),
    ('choices-calligraphy','七款中文','右上角的对勾表示已选字体。七款中文都可免费离线用。')
]:
    file=ROOT/'tmp/ui-layout'/(filename+'.png')
    png=file.read_bytes()
    assert png.startswith(b'\x89PNG\r\n\x1a\n')
    screens.append(dict(title=title,caption=caption,uri='data:image/png;base64,'+base64.b64encode(png).decode('ascii')))
template = r"""<!DOCTYPE html>
<html lang="zh-Hans">
<head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'; script-src 'unsafe-inline'">
<title>书圣模拟器 · 原位排版对照</title>
<style>
:root{font-family:-apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif;color:#183533;background:#f4f6f4;--pine:#086458}
*{box-sizing:border-box}
body{margin:0}
main{max-width:1020px;margin:0 auto;padding:32px clamp(14px,4vw,44px) 20px}
header,.identity,.bar,nav,footer,.tools,figcaption{display:flex;align-items:center}
header,.bar,footer{justify-content:space-between}
header{padding-bottom:18px;border-bottom:1px solid #d6dfd9}
.identity{gap:10px;font-size:18px;font-weight:660}
.mark{background:#07574f;color:white;border-radius:12px;display:inline-grid;place-items:center;width:40px;height:40px;font:italic 28px ui-serif,serif}
.mark sub{font-size:53%;font-style:normal}
small,footer{font-size:13px;color:#58706d;line-height:1.6}
h1{font-weight:650;letter-spacing:-.03em;font-size:clamp(24px,3.2vw,34px);margin:24px 0 12px}
button{color:#335450;font:inherit;cursor:pointer;touch-action:manipulation}
button:focus-visible{outline:3px solid #cf9145;outline-offset:3px}
nav,.choices{display:flex;gap:6px;flex-wrap:wrap}
nav button,.choices button,#swap{background:none;border:1px solid transparent;border-radius:9px;font-size:15px;padding:9px 13px;min-height:44px}
@media(min-width:981px){nav button{padding-inline:7px}.choices{display:grid;grid-template-columns:repeat(8,1fr)}.choices button{padding-inline:3px}}
@media(min-width:681px) and (max-width:980px){nav,.choices{display:grid;grid-template-columns:repeat(6,1fr)}nav button,.choices button{padding-inline:3px}}
nav button[aria-pressed=true],.choices button[aria-pressed=true]{background:var(--pine);color:white}
nav button:hover:not([aria-pressed=true]),.choices button:hover:not([aria-pressed=true]){background:#e4ece9}
#swap{border-color:#c1d3ca;color:var(--pine);background:white}
#native img{display:block;max-width:100%;max-height:68vh;margin:auto;object-fit:contain;border:1px solid #dbe3de;border-radius:12px}
#native p{padding:14px 0 17px}
#native small{display:block;padding-top:14px}
.tools{justify-content:space-between;gap:12px;margin:10px 0 14px}
p{line-height:1.6;margin:0;font-size:15px;color:#425c59}
#guide{white-space:nowrap;font-size:14px;border:1px solid #b9cec5;border-radius:10px;background:white;padding:8px 12px;min-height:44px}
#guide[aria-pressed=true]{background:#e1f0e9;color:#07594e}
.frames{display:grid;gap:16px;grid-template-columns:1fr 1fr}
figure{margin:0;background:white;border:1px solid #dbe3de;border-radius:16px;min-width:0;overflow:hidden}
figcaption{height:54px;padding:0 21px;gap:10px;font-weight:560;color:#4a5f5b;background:#fbfcfb;border-bottom:1px solid #ecf0eb}
figcaption span{font:600 12px ui-monospace,monospace;letter-spacing:.08em}
figure+figure figcaption{background:#e4f1eb;color:var(--pine)}
.view{height:clamp(238px,40vh,392px);display:grid;place-items:center;padding:0 10px}
svg{display:block;height:100%;width:100%;min-width:0;min-height:0;max-height:clamp(256px,49vh,480px)}
.grid{visibility:hidden}
body.lines .grid{visibility:visible}
footer{margin-top:18px;gap:10px}
footer span:last-child{white-space:nowrap}
@media(max-width:680px){
 main{padding-top:18px}header{padding-bottom:12px}h1{margin-top:18px}
 nav button{padding:7px 10px;font-size:14px}
 .frames{gap:8px}.view{padding:0;height:clamp(210px,56vw,360px)}svg{max-height:clamp(210px,56vw,360px)}
 .frames.long{grid-template-columns:1fr}.frames.long .view{padding:0 7px;height:clamp(96px,36vw,210px)}
 figcaption{height:44px;font-size:14px;gap:6px;padding:0 12px}.tools{align-items:center}p,small,footer{font-size:12px}
 footer{flex-wrap:wrap}#guide{padding:7px 9px}footer span:last-child{display:none}
}
</style>
</head>
<body><main>
<header><div class="identity"><div class="mark" aria-hidden="true"><span>v<sub>0</sub></span></div>书圣模拟器</div>
<button id="swap" hidden>查看应用界面</button></header>
<section id="pairs">
<h1>从落笔到原位排版</h1>
<nav aria-label="选择试写内容"></nav>
<div class="tools"><p id="caption" aria-live="polite"></p><button id="guide" aria-pressed="false">显示格线</button></div>
<div class="frames">
<figure><figcaption><span>01</span>原笔迹</figcaption><div class="view" id="raw"></div></figure>
<figure><figcaption><span>02</span>停笔后</figcaption><div class="view" id="clean"></div></figure>
</div>
<footer><span>两图均取自应用导出的 PDF。模拟笔迹在 Mac 上用 PencilKit 测试，格线仅供对位。</span><span>交互对照 · 不接收书写</span></footer>
</section>
<section id="native" hidden>
<h1>书写与阅读</h1>
<div class="choices" role="group" aria-label="选择应用界面"></div>
<p aria-live="polite"></p>
<img alt="书圣模拟器界面">
<small>同一套界面在 Mac Catalyst 上运行的静态截图，使用模拟笔迹。实际 iPad 系统控件可能略有差异。</small>
</section></main>
<script>
const scenes=__SCENES__,nav=document.querySelector("nav"),guide=document.querySelector("#guide");
function choose(i){
 const s=scenes[i];
 document.querySelector(".frames").classList.toggle("long",s.w>1.75*s.h);
 [...nav.children].forEach((button,n)=>button.setAttribute('aria-pressed',i===n));
 document.getElementById("caption").textContent=s.caption;
 for(const id of ["raw","clean"]){
  const x=(52-s.x%52)%52,y=(52-s.y%52)%52;
  const svg='<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 '+s.w+' '+s.h+'" role="img" aria-label="'+s.title+(id==="raw"?"原笔迹":"停笔后")+'">'+
   '<defs><pattern id="lines'+id+'" x="'+x+'" y="'+y+'" width="52" height="52" patternUnits="userSpaceOnUse">'+
   '<path d="M 0 52 V 0 H 52" stroke="#9bbab5" stroke-width=".85" fill="none"/></pattern></defs>'+
   '<image href="'+s[id]+'" width="'+s.w+'" height="'+s.h+'"/>'+
   (s.guides || [[0,0,s.w,s.h]]).map(([l,t,w,h])=>'<rect x="'+l+'" y="'+t+'" width="'+w+'" height="'+h+'" fill="url(#lines'+id+')" class="grid"'+
      (s.guides?' stroke="#83aea6" stroke-width=".7"':'')+'/>').join('')+'</svg>';
  document.getElementById(id).innerHTML=svg;
 }
}
scenes.forEach((s,i)=>{let b=document.createElement('button');b.textContent=s.title;b.onclick=()=>choose(i);nav.append(b)});
guide.onclick=()=>{const value=document.body.classList.toggle("lines");guide.setAttribute("aria-pressed",value);guide.textContent=value?"隐藏格线":"显示格线"};
choose(12);
const layouts=__LAYOUTS__,swap=document.querySelector("#swap"),nativeView=document.querySelector("#native"),pairs=document.querySelector("#pairs"),choices=nativeView.querySelector(".choices");
function showSize(i){
 const current=layouts[i];
 [...choices.children].forEach((button,n)=>button.setAttribute('aria-pressed',i===n));
 nativeView.querySelector("p").textContent=current.caption;
 const img=nativeView.querySelector("img");img.alt="书圣模拟器 · "+current.title;img.src=current.uri;
}
if(layouts.length){
 layouts.forEach((s,i)=>{const b=document.createElement("button");b.textContent=s.title;b.onclick=()=>showSize(i);choices.append(b)});
 swap.hidden=false;
 swap.onclick=()=>{
   nativeView.hidden=!nativeView.hidden;pairs.hidden=!nativeView.hidden;
   swap.textContent=nativeView.hidden?"查看应用界面":"返回笔迹对照";
   if(!nativeView.hidden&&!nativeView.querySelector('img').getAttribute('src'))showSize(0)
 };
}
</script></body></html>"""
out=ROOT/'output/书圣模拟器原位排版预览.html'
out.parent.mkdir(parents=True,exist_ok=True)
for key,value in [('__SCENES__',scenes),('__LAYOUTS__',screens)]:
    template=template.replace(key,json.dumps(value,ensure_ascii=False).replace('<','\\u003c'))
out.write_text(template,encoding='utf-8')
print(out.name,len(scenes),'native export pairs,',len(screens),'app screens')
