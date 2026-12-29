// Compare repeated per-cell edits in the shipped renderer with a fresh layout.
// Run with node tests/render-reuse.cjs using local Playwright and Chromium.
'use strict';
const assert=require('node:assert/strict');
const fs=require('node:fs'), path=require('node:path'), {pathToFileURL}=require('node:url');
const { chromium }=require('playwright');
const app=path.join(__dirname,'..','物理板书.swiftpm','Assets','Web','index.html');
const chrome='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
async function run(){
    const browser=await chromium.launch({headless:true,executablePath:process.env.CHROME_BIN || (fs.existsSync(chrome)?chrome:undefined),
        args:['--disable-background-networking']});
    try {
        const page=await browser.newPage();
        const errors=[];
        page.on('pageerror',e=>errors.push(e.message));
        await page.route('**/*',route=>route.request().url().startsWith('file:') ? route.continue() : route.abort());
        await page.goto(pathToFileURL(app).href);
        const count=await page.evaluate(async ()=>{
            const main=document.querySelector('main');
            const fail=msg=>{throw new Error(msg)};
            function mark(id,value,n,options={}) {
                return {id,value,x:.02+(n%12)*.08,y:.02+Math.floor(n/12)*.12,w:.075,h:.105,slot:'base',math:true,
                    color:'#14202b',role:'math',project:true,...options};
            }
            const list=Array.from({length:60},(_,i)=>mark('k'+i,['F','v','A','x','r','2'][i%6],i));
            function layout(v){
                return layoutInk(v.items,v.width||1280,820,v.face||'A',v.han||'Z',false,true,v.rules||[]);
            }
            function capture(report){
                if (Array.isArray(report)) fail('Stale layout returned');
                const round=n=>Math.round(n*1e5)/1e5;
                const projections=Object.entries(report.projections).sort().map(([id,data])=>[id,data.map(round)]);
                const boxes=Array.from(main.children,el=>{
                    const r=el.getBoundingClientRect(), s=getComputedStyle(el);
                    return [el.className,el.textContent,r.x,r.y,r.width,r.height,s.color,s.backgroundColor,
                        Array.from(el.querySelectorAll('.run,.ink-letter,.latin,.zh'),run=>{
                            const b=run.getBoundingClientRect();
                            return [run.className,getComputedStyle(run).fontFamily,...[b.x,b.y,b.width,b.height].map(round)];
                        })];
                });
                return {boxes,projections,failed:report.failed};
            }
            await layout({items:list});
            const keep=main.children[22], old=main.children[18];
            const edited=list.map((v,i)=>i===18?{...v,value:'y'}:v);
            await layout({items:edited});
            if (keep!==main.children[22] || old.isConnected) fail('Unrelated glyphs were detached or changed glyph remained');
            await layout({items:edited,rules:[{x:.03,y:.4,w:.12,h:.06,fitted:true}]});
            const changes=[];
            const tracking=new MutationObserver(records=>changes.push(...records));
            tracking.observe(main,{childList:true});
            await layout({items:list,rules:[{x:.03,y:.4,w:.18,h:.06,fitted:true}]});
            if (changes.some(r=>[...r.removedNodes].includes(keep))) fail('Reflow detached an unchanged neighbour beside a fraction');
            if (keep!==main.children[23]) fail('Lost order around a bar');
            tracking.disconnect();
            const reorder=[edited[12],...edited.slice(0,11),...edited.slice(13),edited[11]];
            const word=mark('word','office',60,{role:'naturalWord',math:false,w:.34});
            const zh=mark('zh','物理',65,{role:'',math:false,w:.14});
            const sub=mark('sub','0',4,{slot:'lower',w:.025,h:.038});
            const k=mark('k18','\\badcommand',18);
            const cases=[
                {items:edited},{items:reorder},{items:reorder.slice(12).reverse()},
                {items:[word,...reorder,sub,zh]},
                {items:[word,zh,k,...list.slice(19),sub]},{items:[sub,word,zh,...list.slice(19)]},
                {items:[{...word,project:false},zh,...list.slice(19)]},
                {items:[word,zh,...list.slice(19)]},
                {items:[{...word,x:.23},zh,...list.slice(19)]},
                {items:[word,zh,...edited],face:'B',han:'M'},
                {items:[word,zh,...edited],face:'F',han:'L',width:1640},
                {items:[word,zh,...edited],face:'A',han:'C'},
                {items:edited.map(v=>({...v,color:'#c32e3d'}))},
                {items:list,rules:[{x:.03,y:.4,w:.12,h:.06,fitted:true}]},
                {items:list},{items:[{...zh,slot:null,vertical:true},...list.slice(10)]},
                {items:[{...word,slot:null},mark('sum','\\sum_{m=1}^{n}',25,{role:'summation'})]},
                {items:[]},{items:list}
            ];
            const warm=[];
            for (const v of cases) warm.push(capture(await layout(v)));
            if (warm[4].failed.join()!=='k18') fail('Incorrect handling of invalid TeX');
            for (let i=0;i<cases.length;i++) {
                await layout({items:[]});
                const cold=capture(await layout(cases[i]));
                for (const key of Object.keys(cold)) {
                    if (JSON.stringify(cold[key]) !== JSON.stringify(warm[i][key])) {
                        const j=cold[key].findIndex((v,index)=>JSON.stringify(v)!==JSON.stringify(warm[i][key][index]));
                        fail('Mismatched '+key+' at '+i+', '+j+' '+JSON.stringify([cold[key][j],warm[i][key][j]]));
                    }
                }
            }
            const racing=[layout(cases[4]),layout(cases[2]),layout(cases[3])];
            const last=capture((await Promise.all(racing))[2]);
            if (JSON.stringify(last)!==JSON.stringify(warm[3])) fail('Stale result after rapid changes');
            return cases.length;
        });
        assert.deepEqual(errors,[]);
        console.log('PASS',count,'incremental layouts match fresh layouts, DOM reuse, tap geometry, scripts, reorder, invalid input, rapid re-entry');
    } finally {await browser.close()}
}
run().catch(err=>{console.error(err);process.exitCode=1});
