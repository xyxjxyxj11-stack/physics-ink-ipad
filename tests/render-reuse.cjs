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
                return layoutInk(v.items,v.width||1280,820,v.face||'A',v.han||'Z',false,true);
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
                            return [run.className,getComputedStyle(run).fontFamily,getComputedStyle(run).webkitTextStrokeWidth,...[b.x,b.y,b.width,b.height].map(round)];
                        })];
                });
                return {boxes,projections,failed:report.failed};
            }
            await layout({items:list});
            const keep=main.children[22], old=main.children[18];
            const edited=list.map((v,i)=>i===18?{...v,value:'y'}:v);
            await layout({items:edited});
            if (keep!==main.children[22] || old.isConnected) fail('Unrelated glyphs were detached or changed glyph remained');
            function ratio(lines,step=52) {
                const parts=lines.flatMap((r,row)=>r.map(v=>({
                    row,value:v.replace(/^[_^]/,''),color:'#14202b',
                    slot:v[0]==='_'?'lower':v[0]==='^'?'upper':'base'
                })));
                const cols=Math.max(...lines.map(row=>row.filter(v=>!/^[_^]/.test(v)).length));
                return mark('ratio','\\frac{a}{b}',0,{role:'fraction',slot:'group',
                    x:.32,y:.48,w:cols*step/1280,h:lines.length*step/820,
                    parts,lanes:lines.length,em:Math.min(57.6,Math.max(23.4,step*.72))});
            }
            function labelled(item,step,name,subscript=false) {
                const extra=2*step/1280;
                const left=[{row:-1,slot:'base',value:name,color:'#1954be'}];
                if (subscript) left.push({row:-1,slot:'lower',value:'0',color:'#14202b'});
                left.push({row:-1,slot:'base',value:'=',color:'#c32e3d'});
                return {...item,x:item.x-extra,w:item.w+extra,axis:(extra+item.w*.5)/(extra+item.w),
                    value:name+'='+item.value,parts:item.parts.concat(left)};
            }
            const force=ratio([['m','v','^2'],['r']]);
            const young=ratio([['F'],['A'],['\\Delta','L'],['L','_0']]);
            const red={...young,parts:young.parts.map((v,i)=>i===5?{...v,color:'#c32e3d'}:v)};
            const editedRatio=await layout({items:[force,...edited]});
            if (editedRatio.projections.ratio?.length!==24) fail('Lost exponent or fraction rule');
            const changes=[];
            const tracking=new MutationObserver(records=>changes.push(...records));
            tracking.observe(main,{childList:true});
            await layout({items:[young,...list]});
            if (main.querySelectorAll('.frac-line').length!==3 || main.querySelector('.fraction-rule'))
                fail('Compound fraction must have only its three KaTeX rules');
            if (changes.some(r=>[...r.removedNodes].includes(keep))) fail('Reflow detached an unchanged neighbour beside a fraction');
            if (keep!==main.children[23]) fail('Lost order around a bar');
            tracking.disconnect();
            const original=await layout({items:[young]});
            if (original.failed.length || original.projections.ratio.length!==40) fail('Missing compound fraction projections');
            const same=await layout({items:[red]});
            if (JSON.stringify(same)!==JSON.stringify(original)) fail('Changing ink moved an operand');
            const zero=Array.from(main.querySelectorAll('.mord')).find(el=>el.textContent==='0' && el.style.color);
            if (!zero || getComputedStyle(zero).color!=='rgb(195, 46, 61)') fail('Reusing stale subscript colour');
            const basic=await layout({items:[force]});
            const placed=await layout({items:[{...force,x:.52,y:.12}]});
            for(const [i,b] of placed.projections.ratio.entries()){
                if(Math.abs(b-basic.projections.ratio[i]-([.2,-.36,0,0][i%4]))>1e-6) fail('Moving a fraction broke its tap geometry');
            }
            // Exercise the complete supported pitch range, including slim
            // italic descenders, Greek operands and both scripts on one base.
            let stress=0,joined=0;
            for (const step of [32,40,52,64,80,96]) {
                for(const lines of [
                    [['m','v','^2'],['r']], [['v','_0','^2'],['r']],
                    [['F'],['A'],['\\Delta','L'],['L','_0']],
                    [['f'],['j']], [['g','-','a'],['x','+','y']],
                    [['\\rho','L'],['\\pi','r','^2']], [['\\nu'],['\\lambda']],
                    [['x'],['\\gamma'],['p','_0'],['f','^2']],
                    [['j','_1'],['p','^2']], [['F'],['A']]
                ]) {
                    const item=ratio(lines,step);
                    if (lines[0][0]==='F' && lines.length===2) item.h*=.47; // compact, one grid cell
                    const report=await layout({items:[item]}), v=report.projections.ratio;
                    const rules=lines.length===4 ? 3:1;
                    const label=JSON.stringify([lines,step]);
                    if (report.failed.length || !v || v.length!==4*(1+item.parts.length+rules))
                        fail('Incomplete projections '+label);
                    const positions=[];
                    for (let i=0;i<v.length;i+=4) {
                        const [x,y,w,h]=v.slice(i,i+4);
                        if (!(x>=item.x-1e-6 && x+w<=item.x+item.w+1e-6 &&
                              y>=item.y-1e-6 && y+h<=item.y+item.h+1e-6 && w>0 && h>0))
                            fail('Clipped target '+label);
                        positions.push({x:x+w/2,y:y+h/2,w,h});
                    }
                    const axis=positions[1+item.parts.length+Math.floor(rules/2)];
                    if(Math.abs(axis.x-item.x-item.w*.5)>1e-6 || Math.abs(axis.y-item.y-item.h*.5)>1e-6)
                        fail('Off-centre primary rule '+label);
                    const actual=Array.from(main.querySelectorAll('.frac-line'),el=>el.getBoundingClientRect())
                        .sort((a,b)=>a.top-b.top);
                    for(const [i,box] of actual.entries()){
                        const projected=positions[1+item.parts.length+i];
                        if(Math.abs(box.x+box.width/2-projected.x*1280)>.25 ||
                           Math.abs(box.y+box.height/2-projected.y*820)>.25)
                            fail('Rule is not actually at the projected position '+label);
                    }
                    ++stress;
                    for (const [name,sub] of [['E',false],['\\sigma',true]]) {
                        const eq=labelled(item,step,name,sub);
                        const res=await layout({items:[eq]}), data=res.projections.ratio;
                        const expected=4*(1+eq.parts.length+rules);
                        if (res.failed.length || !data || data.length!==expected) fail('Missing joined expression '+label);
                        const rel=4*eq.parts.length, rule=rel+4*(1+Math.floor(rules/2));
                        const mid=i=>data[i+1]+data[i+3]*.5;
                        if (Math.abs(mid(rel)-mid(rule))>1e-6 || data[rel]+data[rel+2]>=data[rule])
                            fail('Equals not on main rule or overlapping it '+label);
                        if (!main.querySelector('.mrel') ||
                            !Array.from(main.querySelectorAll('.mrel')).some(e=>getComputedStyle(e).color==='rgb(195, 46, 61)'))
                            fail('Lost original equals sign ink '+label);
                        for (let j=0;j<data.length;j+=4) {
                            if (data[j]<eq.x-1e-6 || data[j]+data[j+2]>eq.x+eq.w+1e-6 ||
                                data[j+1]<eq.y-1e-6 || data[j+1]+data[j+3]>eq.y+eq.h+1e-6)
                                fail('Clipped label or operand '+label);
                        }
                        ++joined;
                    }
                }
            }
            // A single, ungridded recognition result can contain an entire
            // expression. Its ordinary \frac form must match the display
            // style in the insertion library, including both nested sides.
            for (const tex of [
                'E=\\frac{\\frac{F}{A}}{\\frac{\\Delta L}{L_{0}}}',
                'F=\\frac{mv^{2}}{r}', 'a=\\frac{v^{2}}{r}',
                'x=\\frac{a}{\\frac{b}{c}}'
            ]) {
                async function whole(value) {
                    const cell=mark('whole',value,0,{slot:'',w:.29,h:.36});
                    const report=await layout({items:[cell]});
                    if (report.failed.length || !main.querySelector('.frac-line')) fail('Missing whole '+tex);
                    const nodes=main.querySelectorAll('.frac-line,.mathnormal,.mord,.mrel');
                    return Array.from(nodes,n=>{
                        const r=n.getBoundingClientRect();
                        return [n.textContent,r.x,r.y,r.width,r.height,getComputedStyle(n).fontSize];
                    });
                }
                if (JSON.stringify(await whole(tex))!==JSON.stringify(await whole(tex.replaceAll('\\frac','\\dfrac'))))
                    fail('Inconsistent full expression '+tex);
            }
            const reorder=[edited[12],...edited.slice(0,11),...edited.slice(13),edited[11]];
            const word=mark('word','office',60,{role:'naturalWord',math:false,w:.34});
            const zh=mark('zh','物理',65,{role:'',math:false,w:.14});
            const sub=mark('sub','0',4,{slot:'lower',w:.025,h:.038});
            const k=mark('k18','\\badcommand',18);
            const dark=[word,zh,sub].map(item=>({...item,strokeEm:.035}));
            await layout({items:[word,zh,sub]});
            const mathView=main.children[2],oldWord=main.firstElementChild;
            await layout({items:dark});
            const widths=Array.from(main.querySelectorAll('.run'),node=>parseFloat(getComputedStyle(node).webkitTextStrokeWidth));
            if (mathView!==main.children[2] || oldWord.isConnected ||
                !(widths[0]>0 && widths[1]>0 && widths[2]===0))
                fail('Text weight leaked to math or reused an old weight');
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
                {items:[young,...list]}, {items:[red,...list]}, {items:[{...young,x:.51},...list]},
                {items:[{...young,y:.13},...list]}, {items:[force,...list]},
                {items:[{...force,em:28},...list]}, {items:[{...force,parts:force.parts.slice(0,3)}]},
                {items:[ratio([['v','_0','^2'],['r']])]},
                {items:list},{items:[{...zh,slot:null,vertical:true},...list.slice(10)]},
                {items:[{...word,slot:null},mark('sum','\\sum_{m=1}^{n}',25,{role:'summation'})]},
                {items:[labelled(young,52,'E'),word,zh]},
                {items:[{...labelled(young,52,'E'),axis:.63},word,zh]},
                {items:[labelled(force,52,'F',true),word,zh]},
                {items:[{...labelled(young,52,'E'),axis:1.1},word,zh]},
                {items:dark},{items:[word,zh,sub]},
                {items:[{...zh,vertical:true,strokeEm:.018},word,sub]},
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
            return {reuse:cases.length,stress,joined};
        });
        assert.deepEqual(errors,[]);
        console.log('PASS',count.stress,'fraction geometry checks over pitches 32 to 96 and four whole expressions');
        console.log('PASS',count.joined,'joined equation layouts with ink colours, subscripts and measured equals signs');
        console.log('PASS',count.reuse,'incremental layouts match fresh layouts, DOM reuse, tap geometry, scripts, reorder, invalid input, rapid re-entry');
    } finally {await browser.close()}
}
run().catch(err=>{console.error(err);process.exitCode=1});
