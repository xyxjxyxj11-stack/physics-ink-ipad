"""Pack unaltered crops from tests/board-grid.swift as an offline, interactive comparison.
First run zsh tools/board-grid-probe.zsh --regular --proof.
Run python3 tests/ui-layout.py before packing to include native layout captures.
"""
from pathlib import Path
import base64
import json
import struct

ROOT = Path(__file__).resolve().parents[1]
labels = [
    ('symbols', '横写和角标', '主字母、上标、下标各占一个位置，下一格的字母独立排版。', 82, 82),
    ('vertical', '竖写', '从上到下写 F、等号、m 和 a，四个符号仍然排在同一列。', 60, 180),
    ('colors', '换色和标记', '蓝色的 v、绿色的 0 和红色的 2 分别保留颜色。黄色记号笔不参与识别。', 80, 86),
    ('partial', '擦掉一部分', '局部擦掉 v 的左侧笔画后，原来的 v 和两个角标仍保持完整。', 80, 86),
    ('removed', '只擦上标', '擦掉上标 2 的全部原笔画后，只留下原位置的 v 和下标 0。', 80, 86),
    ('marker', '只留记号笔', '移除书写笔迹后，纸面只保留黄色标记。', 80, 86),
]
scenes=[]
for name,title,caption,x,y in labels:
    item = dict(title=title,caption=caption,x=x,y=y)
    for side in ('raw','clean'):
        p = ROOT/'tmp/grid-proof'/(name+'-'+side+'.png')
        png = p.read_bytes()
        assert png[:8]==b'\x89PNG\r\n\x1a\n'
        w,h = struct.unpack('>II',png[16:24])
        if side=='raw':
            item.update(w=w//3,h=h//3)
        assert (w,h)==(item['w']*3,item['h']*3)
        item[side] = 'data:image/png;base64,'+base64.b64encode(png).decode('ascii')
    scenes.append(item)
screens=[]
for filename,title,caption in [
    ('board-1194','横屏','书写、记号笔、选色和橡皮在左侧，公式库、分享和更多在右侧。'),
    ('portrait','竖屏','竖屏新建的空白页会使用竖版纸张。已经写过的纸张保持原方向。'),
    ('board-320','窄分屏','更多工具收入右上角的菜单。双指放大纸面后，可以继续按格书写。'),
    ('blank','新建页','第一笔前可设置格距，也可以切换到无格模式写分式。')
]:
    file=ROOT/'tmp/ui-layout'/(filename+'.png')
    if not file.exists():
        screens=[]
        break
    png=file.read_bytes()
    assert png.startswith(b'\x89PNG\r\n\x1a\n')
    screens.append(dict(title=title,caption=caption,uri='data:image/png;base64,'+base64.b64encode(png).decode('ascii')))
template = r"""<!DOCTYPE html>
<html lang="zh-Hans">
<head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'; script-src 'unsafe-inline'">
<title>物理板书 · 原位排版对照</title>
<style>
:root{font-family:-apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif;color:#183533;background:#f4f6f4;--pine:#086458}
*{box-sizing:border-box}
body{margin:0}
main{max-width:1020px;margin:0 auto;padding:32px clamp(14px,4vw,44px) 20px}
header,.identity,.bar,nav,footer,.tools,figcaption{display:flex;align-items:center}
header,.bar,footer{justify-content:space-between}
header{padding-bottom:18px;border-bottom:1px solid #d6dfd9}
.identity{gap:10px;font-size:18px;font-weight:660}
.mark{background:#07574f;color:white;border-radius:12px;display:inline-grid;place-items:center;width:40px;height:40px;font:italic 28px Baskerville,Georgia,serif}
.mark sub{font-size:53%;font-style:normal}
small,footer{font-size:13px;color:#58706d;line-height:1.6}
h1{font-weight:650;letter-spacing:-.03em;font-size:clamp(24px,3.2vw,34px);margin:24px 0 12px}
button{color:#335450;font:inherit;cursor:pointer;touch-action:manipulation}
button:focus-visible{outline:3px solid #cf9145;outline-offset:3px}
nav,.choices{display:flex;gap:6px;flex-wrap:wrap}
nav button,.choices button,#swap{background:none;border:1px solid transparent;border-radius:9px;font-size:15px;padding:9px 13px;min-height:44px}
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
.view{height:clamp(256px,49vh,480px);display:grid;place-items:center;padding:0 10px}
svg{display:block;height:100%;width:100%;min-width:0;min-height:0;max-height:clamp(256px,49vh,480px)}
.grid{visibility:hidden}
body.lines .grid{visibility:visible}
footer{margin-top:18px;gap:10px}
footer span:last-child{white-space:nowrap}
@media(max-width:680px){
 main{padding-top:18px}header{padding-bottom:12px}h1{margin-top:18px}
 nav button{padding:7px 10px;font-size:14px}
 .frames{gap:8px}.view{padding:0;height:clamp(210px,56vw,360px)}svg{max-height:clamp(210px,56vw,360px)}
 figcaption{height:44px;font-size:14px;gap:6px;padding:0 12px}.tools{align-items:center}p,small,footer{font-size:12px}
 footer{flex-wrap:wrap}#guide{padding:7px 9px}footer span:last-child{display:none}
}
</style>
</head>
<body><main>
<header><div class="identity"><div class="mark" aria-hidden="true"><span>v<sub>0</sub></span></div>物理板书</div>
<button id="swap" hidden>查看应用界面</button></header>
<section id="pairs">
<h1>从落笔到原位排版</h1>
<nav aria-label="选择试写内容"></nav>
<div class="tools"><p id="caption" aria-live="polite"></p><button id="guide" aria-pressed="false">显示格线</button></div>
<div class="frames">
<figure><figcaption><span>01</span>原笔迹</figcaption><div class="view" id="raw"></div></figure>
<figure><figcaption><span>02</span>停笔后</figcaption><div class="view" id="clean"></div></figure>
</div>
<footer><span>左、右均取自应用的 PDF 导出。模拟笔迹在 Mac 上使用 PencilKit 测试，格线仅供对位。</span><span>交互对照 · 不接收书写</span></footer>
</section>
<section id="native" hidden>
<h1>书写界面</h1>
<div class="choices" role="group" aria-label="选择界面尺寸"></div>
<p aria-live="polite"></p>
<img alt="物理板书界面">
<small>同一套界面在 Mac Catalyst 上运行的静态截图，使用模拟笔迹。实际 iPad 系统控件可能略有差异。</small>
</section></main>
<script>
const scenes=__SCENES__,nav=document.querySelector("nav"),guide=document.querySelector("#guide");
function choose(i){
 const s=scenes[i];
 [...nav.children].forEach((button,n)=>button.setAttribute('aria-pressed',i===n));
 document.getElementById("caption").textContent=s.caption;
 for(const id of ["raw","clean"]){
  const x=(52-s.x%52)%52,y=(52-s.y%52)%52;
  const svg='<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 '+s.w+' '+s.h+'" role="img" aria-label="'+s.title+(id==="raw"?"原笔迹":"停笔后")+'">'+
   '<defs><pattern id="lines'+id+'" x="'+x+'" y="'+y+'" width="52" height="52" patternUnits="userSpaceOnUse">'+
   '<path d="M 0 52 V 0 H 52" stroke="#9bbab5" stroke-width=".85" fill="none"/></pattern></defs>'+
   '<image href="'+s[id]+'" width="'+s.w+'" height="'+s.h+'"/>'+
   '<rect width="100%" height="100%" fill="url(#lines'+id+')" class="grid"/></svg>';
  document.getElementById(id).innerHTML=svg;
 }
}
scenes.forEach((s,i)=>{let b=document.createElement('button');b.textContent=s.title;b.onclick=()=>choose(i);nav.append(b)});
guide.onclick=()=>{const value=document.body.classList.toggle("lines");guide.setAttribute("aria-pressed",value);guide.textContent=value?"隐藏格线":"显示格线"};
choose(0);
const layouts=__LAYOUTS__,swap=document.querySelector("#swap"),nativeView=document.querySelector("#native"),pairs=document.querySelector("#pairs"),choices=nativeView.querySelector(".choices");
function showSize(i){
 const current=layouts[i];
 [...choices.children].forEach((button,n)=>button.setAttribute('aria-pressed',i===n));
 nativeView.querySelector("p").textContent=current.caption;
 const img=nativeView.querySelector("img");img.alt="物理板书 · "+current.title;img.src=current.uri;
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
out=ROOT/'output/物理板书原位排版预览.html'
out.parent.mkdir(parents=True,exist_ok=True)
for key,value in [('__SCENES__',scenes),('__LAYOUTS__',screens)]:
    template=template.replace(key,json.dumps(value,ensure_ascii=False).replace('<','\\u003c'))
out.write_text(template,encoding='utf-8')
print(out.name,len(scenes),'native export pairs,',len(screens),'app screens')
