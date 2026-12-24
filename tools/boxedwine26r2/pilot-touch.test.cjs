const assert=require('node:assert/strict'),vm=require('node:vm'),fs=require('node:fs'),path=require('node:path');
const code=fs.readFileSync(process.argv[2]||path.join(__dirname,'pilot-touch.js'),'utf8');
function init(search){
 class Canvas{
   constructor(){this.width=1024;this.height=768;}
   getBoundingClientRect(){return {left:20,top:30,width:512,height:384};}
   setPointerCapture(){}
 }
 const canvas=new Canvas(), events=new Map(), called=[];
 let time=100, frame, panel, timeout, attrs={};
 const deck={contains:target=>target===canvas};
 const elements={dropzone:deck,canvas,'boxedwine-webgl-canvas-0':canvas};
 const win={location:{search},Module:{
  __boxedwineInputHandlersInstalled:true,
  _boxedwineEmscriptenMouseMove(...a){called.push(['m',...a]);},
  _boxedwineEmscriptenMouseButton(...a){called.push(['b',...a]);}
 },getComputedStyle(){return {display:'block',visibility:'visible'};},
 addEventListener(k,f){events.set(k,(events.get(k)||[]).concat([f]));},
 setTimeout(f){timeout=f;return 1;},clearTimeout(){timeout=null;}};
 const doc={getElementById:id=>elements[id],
   createElement:()=>({style:{},setAttribute(k,v){attrs[k]=v}}),body:{appendChild(o){panel=o;}}};
 vm.runInNewContext(code,{window:win,document:doc,HTMLCanvasElement:Canvas, URLSearchParams,
   performance:{now:()=>time,timeOrigin:1700000000000},requestAnimationFrame:f=>{frame=f;}});
 const run=(type,x={})=>{
   const e={type,pointerType:'touch',isPrimary:true,pointerId:23,button:0,clientX:50,clientY:60,target:canvas,isTrusted:true,
     preventDefault(){this.prevented=true;},stopImmediatePropagation(){this.stopped=true;},...x};
   for(const listener of events.get(type)||[]){listener(e);if(e.stopped)break;}
   return e;
 };
 return {run,called,t:x=>{time=x;},frame:x=>frame(x),getPanel:()=>panel,timeout:()=>timeout?.(),attrs};
}
let a=init('');
assert.equal(a.getPanel(),undefined);
a.run('pointerdown');a.run('pointerup');
assert.deepEqual(a.called,[['m',60,60,0],['b',1,0,60,60,0],['b',0,0,60,60,0]]);
assert(a.run('mousedown').stopped);
assert(!a.run('pointerdown',{pointerType:'pen'}).stopped);
assert(!a.run('touchstart',{changedTouches:[{touchType:'stylus',target:null}]}).stopped);
a=init('?inkTiming=1');
assert.equal(a.getPanel().id,'inkTimingState');
assert.equal(a.attrs['aria-live'],'polite');
assert.match(a.getPanel().style.cssText,/position:fixed/);
a.run('pointerdown');a.frame(100);a.frame(116);a.t(143);a.run('pointermove',{clientX:2000,timeStamp:103});a.run('pointercancel');
assert.match(a.getPanel().textContent,/入力待ち 40\/40\/40.*フレーム間隔 16\/16\/16.*Wineへ渡す処理 0\/0\/0.*移動 1 件/);
assert.deepEqual(a.called,[['m',60,60,0],['b',1,0,60,60,0],['m',1023,60,0],['b',0,0,1023,60,0]]);
a=init('?inkTiming=1');
a.run('pointerdown',{pointerType:'pen'});a.frame(100);a.frame(116);a.t(143);
a.run('pointermove',{timeStamp:111,pointerType:'pen'});a.timeout();
assert.match(a.getPanel().textContent,/入力待ち 32\/32\/32.*移動 1 件/);
assert.equal(a.called.length,0);
console.log('PASS: visible opt-in panel, preserved finger/pen routing, finger, pen and timeout readouts');
