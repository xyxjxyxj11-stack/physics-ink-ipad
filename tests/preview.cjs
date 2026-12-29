const {chromium}=require("playwright"), assert=require("assert"), {pathToFileURL}=require("url"),path=require("path");
(async()=>{
 const systemChrome='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
 const browser=await chromium.launch({executablePath:process.env.CHROME_BIN || (require('fs').existsSync(systemChrome)?systemChrome:undefined),headless:true,args:['--disable-background-networking']});
 try{
 for (const [width,height] of [[1050,854],[390,844],[1194,834],[834,1194],[320,680]]){
  const page=await browser.newPage({viewport:{width,height},offline:true});
  const errors=[],urls=[];
  page.on("console",m=>{if(m.type()==="error")errors.push(m.text())});
  page.on("pageerror",e=>errors.push(e.message));
  page.on("request",r=>{if(/^https?:/i.test(r.url()))urls.push(r.url())});
  await page.goto(pathToFileURL(path.resolve("output/物理板书原位排版预览.html")).href);
  assert.equal(await page.locator('nav button').count(),13);
  for(let i=0;i<13;i++){
   await page.locator('nav button').nth(i).click();
   assert.equal(await page.locator('nav button[aria-pressed="true"]').count(),1);
   await page.evaluate(async()=>Promise.all(Array.from(document.querySelectorAll('image')).map(n=>{const im=new Image();im.src=n.getAttribute('href');return im.decode()})));
   const sizes=await page.evaluate(()=>[document.documentElement.scrollWidth,window.innerWidth,...Array.from(document.querySelectorAll('svg')).map(s=>s.clientWidth)]);
   assert(sizes[0]<=sizes[1]&&sizes[2]===sizes[3]&&sizes[3]>=128, sizes.join(', '));
   if(width===1050&&i===5)await page.screenshot({path:"output/格纸排版实测.png",fullPage:true});
   if(width===1050&&i===0)await page.screenshot({path:"output/积分原位排版实测.png",fullPage:true});
   if(width===1050&&i===3)await page.screenshot({path:"output/核衰变排版实测.png",fullPage:true});
   if(width===1050&&i===12)await page.screenshot({path:"output/复合分式手写与排版.png",fullPage:true});
   if(width===1050&&i===11)await page.screenshot({path:"output/题纸局部排版实测.png",fullPage:true});
   await page.locator('#guide').click();
   assert.equal(await page.locator('.grid').first().evaluate(node=>getComputedStyle(node).visibility),'visible');
   assert.equal(await page.locator('.grid').count(),i===11?4:2);
   await page.locator('#guide').click();
  }
  await page.locator('#swap').click();
  assert.equal(await page.locator('.choices button').count(),44);
  for(let i=0;i<44;i++){
   await page.locator('.choices button').nth(i).click();
   await page.locator('#native img').evaluate(img=>img.decode());
   assert.equal(await page.locator('.choices button[aria-pressed="true"]').count(),1);
   const [scroll,windowWidth,source]=await page.evaluate(()=>[document.documentElement.scrollWidth,window.innerWidth,document.querySelector('#native img').naturalWidth]);
   assert(scroll<=windowWidth);assert.equal(source,[1194,1194,1194,1194,1194,1194,772,772,1194,1194,1194,1194,1194,1194,834,320,355,1194,1000,700,1000,980,772,772,772,1194,1194,1194,1194,1194,1194,834,834,680,920,630,518,1194,386,386,1194,605,1194,458][i]);
   if(width===1050&&i===0)await page.screenshot({path:'output/应用界面实测.png',fullPage:true});
  }
  await page.locator('#swap').click();
  assert.equal(await page.locator('#pairs').isVisible(),true)
  assert.equal(errors.length+urls.length,0,JSON.stringify([errors,urls]));
  console.log("PASS",width,height,"13 native sample pairs, 44 app views, grid, offline");
  await page.close()
 }
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1})
