const assert=require('node:assert/strict'), vm=require('node:vm'), fs=require('node:fs'), path=require('node:path');
class Canvas {
  constructor(){this.width=1024;this.height=768;}
  getBoundingClientRect(){return {left:20,top:30,width:512,height:384};}
  setPointerCapture(){}
}
const canvas=new Canvas();
const events={}, called=[]; let t=100, frame;
const shortcut={addEventListener(k,f){events['shortcut']=f;}};
const win={location:{search:'?inkTiming=1'},Module:{
  __boxedwineInputHandlersInstalled:true,
  _boxedwineEmscriptenMouseMove(...a){called.push(['m',...a]);},
  _boxedwineEmscriptenMouseButton(...a){called.push(['b',...a]);},
  _boxedwineEmscriptenKey(...a){called.push(['k',...a]);}
}, getComputedStyle(){return {display:'block',visibility:'visible'};},addEventListener(k,f){events[k]=f;}};
const elems={dropzone:{contains:x=>x===canvas},canvas,'boxedwine-webgl-canvas-0':canvas,'pilot-new-canvas':shortcut};
const out={style:{},textContent:''};
elems.controls={appendChild(o){assert.equal(o,out);}};
const context={window:win,document:{getElementById:id=>elems[id],createElement:()=>out},HTMLCanvasElement:Canvas,
 URLSearchParams,performance:{now:()=>t,timeOrigin:1700000000000},requestAnimationFrame:f=>{frame=f;}};

vm.runInNewContext(fs.readFileSync(process.argv[2] || path.join(__dirname,'pilot-touch.js'),'utf8'),context);
const run=(type,extra={})=>{
 const e={type,pointerType:'touch',isPrimary:true,pointerId:23,clientX:50,clientY:60,target:canvas,isTrusted:true,
  preventDefault(){this.prevented=true;},stopImmediatePropagation(){this.stopped=true;},...extra};
 events[type](e); return e;
};
run('pointerdown');run('pointerup');
assert.deepEqual(called.splice(0),[['m',60,60,0],['b',1,0,60,60,0],['b',0,0,60,60,0]]);
for(const type of ['mousedown','mouseup','click']) assert(run(type).stopped);
assert(!run('mousedown',{clientX:80}).stopped);
assert(!run('pointerdown',{pointerType:'pen'}).stopped);
assert(!run('touchstart',{changedTouches:[{touchType:'stylus',target:canvas}]}).stopped);
assert(run('touchstart',{changedTouches:[{touchType:'direct',target:canvas}]}).stopped);
run('pointerdown');frame(100);frame(116);t=143;run('pointermove',{clientX:2000,timeStamp:103});run('pointercancel');run('lostpointercapture');
assert.deepEqual(called.splice(0),[['m',60,60,0],['b',1,0,60,60,0],['m',1023,60,0],['b',0,0,1023,60,0]]);
assert.match(out.textContent,/入力待ち 40\/40\/40/);
assert.match(out.textContent,/ブラウザのフレーム間隔 16\/16\/16/);
console.log('PASS: single finger down/up, compat and pen routing, cancellation, diagnostics summary');
