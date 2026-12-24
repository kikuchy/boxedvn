const {chromium}=require('playwright');
const u=new URL(process.env.BOXEDWINE_TEST_PLAYER||'http://127.0.0.1:8750/player/index.html');
if(!['127.0.0.1','localhost','[::1]'].includes(u.hostname)||u.search||u.hash)throw Error('A query-free loopback URL is required');
(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROMIUM_PATH||undefined,headless:true,args:['--disable-dev-shm-usage','--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader']});
 try {
  for(const mode of ['fixture','pointer','virtual']){
   const fixture=mode==='fixture', virtual=mode==='virtual';
   const page=await browser.newPage({viewport:{width:1120,height:900}});
   const key=fixture?'BWPEN':'BWPOINTER', app='webpen-'+mode+'.zip';
   const ready=page.waitForEvent('console',{predicate:m=>m.text().startsWith(key+' READY')||m.text().startsWith(key+' FAIL'),timeout:150000});
   const done=page.waitForEvent('console',{predicate:m=>m.text().startsWith(key+' PASS')||m.text().startsWith(key+' FAIL'),timeout:190000});
   ready.catch(()=>{});done.catch(()=>{});
   page.on('console',m=>{if(m.text().startsWith(key))console.log(m.text());});
   await page.addInitScript(()=>window.addEventListener('pointerdown',e=>{
     if(e.pointerType==='pen')window.__lastPen={id:e.pointerId,target:e.target};
   },true));
   await page.goto(u.href+'?root=TinyCore15Wine11.0-web.zip&app='+app+'&p=PROBE.EXE&auto=true&env=%22WINEDLLOVERRIDES:wintab32=n%22&wine-override=nomono&rootBase=../data/&appBase=../data/&sound=false&storage=memory&resolution=640x480&'+(fixture?'webpen-fixture=1':'webpen=1'+(virtual?'&webpen-virtual-hover=1':'')),{waitUntil:'domcontentloaded'});
   const start=await ready;
   if(!start.text().startsWith(key+' READY'))throw Error(start.text());
   if(!fixture){
    const cdp=await page.context().newCDPSession(page);
    const rect=await page.locator('#boxedwine-webgl-canvas-0:visible,#canvas:visible').last().boundingBox();
    if(!rect||rect.width<120||rect.height<110)throw Error('No player canvas');
    const send=(type,x,y,force)=>cdp.send('Input.dispatchMouseEvent',{type,x,y,force,pointerType:'pen',button:type==='mouseMoved'?'none':'left',buttons:type==='mouseReleased'?0:1,clickCount:type==='mouseMoved'?0:1});
    for(let i=0;i<100;i++){
     const x=Math.floor(rect.x+rect.width/2-28),y=Math.floor(rect.y+rect.height/2-20)+(i%10)*3;
     await send('mousePressed',x,y,.25);
     if(virtual)await page.waitForTimeout(40);
     await send('mouseMoved',x+12,y,.5);
     await send('mouseMoved',x+24,y,.75);
     if(i%10===9)await page.evaluate(()=>{
      const p=window.__lastPen;
      if(!p)throw Error('No pen pointer');
      p.target.dispatchEvent(new PointerEvent('pointercancel',{bubbles:true,cancelable:true,pointerId:p.id,pointerType:'pen',isPrimary:true}));
     });
     await send('mouseReleased',x+24,y,0);
     await page.waitForTimeout(30);
    }
   }
   const verdict=(await done).text();
   if(!verdict.includes(fixture?'BWPEN PASS 512':virtual?'BWPOINTER PASS 500 samples, 100 virtual-precontact strokes':'BWPOINTER PASS 400 samples, 100 strokes'))throw Error(verdict);
   await page.close();
  }
 }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1});
