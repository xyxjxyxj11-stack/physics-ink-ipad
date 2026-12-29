// Regenerate the bundled vector pages only when the catalogue or KaTeX changes.
// The iPad never needs Chromium or a network connection. Use local fonts only.
'use strict';
const fs=require('node:fs'), path=require('node:path'), {pathToFileURL}=require('node:url');
const {chromium}=require('playwright');
const root=path.resolve(__dirname,'..','物理板书.swiftpm','Assets');
const read=name=>JSON.parse(fs.readFileSync(path.join(root,name),'utf8'));
const all=read('FormulaExtras.json').concat(read('Edexcel.json'));
const tones=['#14202B','#1954BE','#087263','#C32E3D','#7042AC','#AD4B0B'];
const output=path.resolve(process.argv[2] || path.join(__dirname,'..','tmp','formula-plates'));
if(new Set(all.map(e=>e.id)).size!==all.length) throw Error('Repeated equation id');
fs.mkdirSync(output,{recursive:true});
const chrome='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
(async()=>{
  const browser=await chromium.launch({headless:true,executablePath:process.env.CHROME_BIN || (fs.existsSync(chrome)?chrome:undefined),
    args:['--disable-background-networking']});
  try {
    const page=await browser.newPage();
    await page.route('**/*',route=>route.request().url().startsWith('file:')?route.continue():route.abort());
    await page.goto(pathToFileURL(path.join(root,'Web/index.html')).href);
    await page.emulateMedia({media:'print'});
    const boxes=await page.evaluate(async ({all,tones})=>{
      const main=document.querySelector('main');
      document.title='PhysicsInk';
      const style=document.createElement('style');
      style.textContent='@page{margin:0;size:1248px 384px} html,body,main{width:1248px;margin:0;padding:0;overflow:visible;-webkit-print-color-adjust:exact} section{height:384px;break-after:page;display:flex;align-items:center;justify-content:center} section:last-child{break-after:auto} section .katex{font-size:48px;line-height:normal} section>span{display:inline-block;white-space:nowrap;flex-shrink:0}';
      document.head.append(style);
      main.replaceChildren();
      for(const row of all){
        const el=document.createElement('span');
        katex.render('\\displaystyle '+row.tex,el,{displayMode:false,throwOnError:true,trust:false,strict:'ignore',output:'html',maxSize:6,maxExpand:180,minRuleThickness:0.05});
        for(const tone of tones){
          const line=document.createElement('section');
          line.style.color=tone;
          line.append(el.cloneNode(true));main.append(line);
        }
      }
      void main.offsetHeight; await document.fonts.ready;
      for (const font of document.fonts) if(font.status==='error') throw Error('Failed local font '+font.family);
      return all.map((row,i)=>{
        const parent=main.children[i*tones.length];
        const b=parent.firstChild.getBoundingClientRect(),outer=parent.getBoundingClientRect();
        if(b.width<2 || b.width>1224 || b.height<2 || b.height>360)throw Error('Unexpected size '+row.id);
        return [row.id,row.tex,Math.round((b.x-outer.x)*.75),Math.round((b.y-outer.y)*.75),Math.round(b.width*.75),Math.round(b.height*.75)];
      });
    },{all,tones});
    await page.pdf({path:path.join(output,'FormulaPlates.pdf'),preferCSSPageSize:true,
      displayHeaderFooter:false,printBackground:true,tagged:false,outline:false});
    fs.writeFileSync(path.join(output,'layout.json'),JSON.stringify({tones,boxes})+'\n');
    console.log('Wrote',all.length,'equations in',tones.length,'ink colours.');
  } finally {await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
