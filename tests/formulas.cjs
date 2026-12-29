const path=require("path"),fs=require("fs")
const {chromium}=require(path.join(process.env.HOME,'.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright'))
const root=path.resolve(__dirname,'../物理板书.swiftpm/Assets/Web')
const katex=require(path.join(root,'katex.min.js'))
const eqs=[String.raw`v^2=v_0^2+2as`,String.raw`g=9.81\,\mathrm{m\,s^{-2}}`,String.raw`E_{\mathrm{k}}=\frac{1}{2}mv^2`,String.raw`v_0=12\,\mathrm{m\,s^{-1}}`,String.raw`F=ma`,String.raw`x=x_0+v_0t+\frac{1}{2}at^2`,String.raw`F=G\frac{m_1m_2}{r^2}`,String.raw`E=mc^2`,String.raw`\Delta E_{\mathrm{p}}=mg\Delta h`,String.raw`a=\frac{v-u}{t}`,String.raw`2x+3=5`,String.raw`I_1+I_2=I_3`,String.raw`\lambda=\frac{v}{f}`,String.raw`s=ut+\frac{1}{2}at^2`,String.raw`P=I^2R`,String.raw`v_{\max}=\omega A`]
;(async()=>{
const html='<!doctype html><meta charset="utf-8"><link rel="stylesheet" href="file://'+root+'/katex.min.css"><style>body{color:#12202e;background:#fff} section{display:table;font-size:44px;padding:25px 32px;}</style>'+eqs.map(e=>'<section>'+katex.renderToString(e,{displayMode:true})+'</section>').join('')
fs.writeFileSync('tmp/work/math.html',html)
const b=await chromium.launch({executablePath:'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',headless:true,args:['--disable-background-networking']})
try {
const p=await b.newPage({viewport:{width:1150,height:950},deviceScaleFactor:1.5})
await p.goto('file://'+path.resolve('tmp/work/math.html'));await p.evaluate(()=>document.fonts.ready)
for (const [n,e] of eqs.entries()) await p.locator('section').nth(n).screenshot({path:'tmp/lines/z'+String(n).padStart(2,'0')+'.png'})
fs.writeFileSync('tmp/work/eqs.json',JSON.stringify(eqs))
} finally {await b.close()}
})()
