const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const {createContext, runInContext} = require('node:vm');
const {test} = require('node:test');
const source = readFileSync(new URL('../App/Web/st-jit/measure-ink.js', 'file://' + __filename), 'utf8');

function fixture(mount, partial) {
    let time = 0, token = 0;
    const timers = new Map(), listeners = new Map(), rows = [];
    const output = {style:{}, setAttribute(){}};
    class Canvas { putImageData() {} }
    const surface = {id:'boxedwine-webgl-canvas-0', getBoundingClientRect: () => ({left:0,top:0,width:24,height:24})};
    const window = {
        CanvasRenderingContext2D: Canvas,
        Module: {__boxedwineInputHandlersInstalled: true, _boxedwineEmscriptenMouseMove() {time += 2;}},
        webkit: {messageHandlers:{bvn:{postMessage(message) {
            rows.push(JSON.parse(message.value.slice(7)));
            return Promise.resolve();
        }}}},
        addEventListener(name, callback) {listeners.set(name, callback);}
    };
    const scope = createContext({
        window, document:{createElement:() => output, body:{append(){}}, getElementById:() => surface},
        performance:{now:() => time, timeOrigin:0}, console:{info(){}},
        setTimeout(fn, ms) {timers.set(++token,{fn, at:time+ms}); return token;},
        clearTimeout(id) {timers.delete(id);}
    });
    runInContext(source, scope);
    const probe = window.BVNInk;
    probe.ready({mount}, partial);
    const pixels = new Uint8Array(24 * 24 * 4).fill(255);
    const frame = t => {time = t; probe.present(() => {time += 1;}, null, [24,24,pixels.buffer]);};
    const pointer = (type,t,x,y) => {
        time = t;
        listeners.get('pointer'+type)({pointerId:1,isPrimary:true,button:0,pointerType:'touch',
            target:surface,clientX:x,clientY:y,timeStamp:t-4});
    };
    const ink = (x,y,dark) => {for(const xx of [x,x+1]) pixels.fill(dark?0:255,(y*24+xx)*4,(y*24+xx)*4+3);};
    const tick = t => {time=t;for(const [id,o] of timers)if(o.at<=t){timers.delete(id);o.fn();}};
    return {probe, rows, output, frame, pointer, ink, tick, window,
        canvas: Object.assign(new Canvas(), {canvas:surface}), setTime(t){time=t;}};
}

test('reports visible ink only after it persists past release; reports overlapping D: read', async () => {
    const a = fixture('fixture',true);
    a.frame(1);
    a.pointer('down',10,4,5);
    a.pointer('move',40,7,8);
    a.window.Module._boxedwineEmscriptenMouseMove(7,8,0);
    let resolve;
    a.setTime(50);
    const p = a.probe.folder(() => a.probe.list(() => new Promise(r => {resolve = r;})),null,['poll']);
    a.ink(7,8,true);
    a.setTime(73);
    const sampled = a.probe.conversionStart();
    a.setTime(76); a.probe.conversionEnd(sampled);
    a.canvas.putImageData({width:1024,height:768}, 0,0,5,5,512,512);
    a.frame(80);
    a.setTime(90); resolve(true); assert.equal(await p,true);
    a.pointer('up',100,7,8);
    a.frame(150);
    a.tick(2600);
    assert.equal(a.rows.length,1);
    const r = a.rows[0];
    assert.equal(r.event,'4/4');
    assert.equal(r.dispatch,'2/2');
    assert.equal(r.draw,'40/40');
    assert.equal(r.matched,1);
    assert.equal(r.present,'1/1');
    assert.equal(r.rgba,'3/3');
    assert.equal(r.presents,1);
    assert.equal(r.submittedMiB,1);
    assert.equal(r.mode,'partial');
    assert.equal(r.lists,1);
    assert.equal(r.listMs,'40/40');
    assert.deepEqual(r.folder,[['poll',40,false]]);
    assert.match(a.output.textContent,/差分/);
    assert.doesNotMatch(JSON.stringify(r),/fixture|clientX|pressure/);
});

test('a transient cursor/mark and an unmounted D: are not reported as a completed ink sample', () => {
    const a = fixture(null,false);
    a.frame(1);
    a.pointer('down',10,4,5);
    a.pointer('move',40,7,8);
    a.ink(7,8,true);
    a.frame(80);
    a.ink(7,8,false);
    a.pointer('up',100,7,8);
    a.frame(150);
    a.tick(2600);
    assert.equal(a.rows[0].matched,0);
    assert.equal(a.rows[0].draw,'—');
    assert.equal(a.rows[0].dispatch,'—');
    assert.equal(a.rows[0].mode,'full');
    assert.deepEqual(a.rows[0].folder,[]);
    assert.match(a.output.textContent,/D: 未接続/);
});

test('a normal UI tap produces no stroke report', () => {
    const a = fixture(null,false);
    a.frame(1);
    a.pointer('down',10,4,5);
    a.pointer('up',20,4,5);
    a.frame(150);
    a.tick(2600);
    assert.equal(a.rows.length,0);
});

test('isolates guest X11 queue, the corresponding input-to-ink phases, and composition', () => {
    const a = fixture(null,true);
    a.frame(1);
    a.pointer('down',10,4,5);
    a.pointer('move',40,7,8);
    a.setTime(64);
    a.probe.x11Read(7,8,24);
    a.probe.x11Read(19,20,100); // not this ink point
    a.setTime(66);
    const start = a.probe.compositeStart();
    a.setTime(70); a.probe.compositeEnd(start);
    a.ink(7,8,true);
    a.frame(80);
    a.pointer('up',100,7,8);
    a.frame(150);
    a.tick(2600);
    assert.equal(a.rows[0].x11Queue,'24/100');
    assert.equal(a.rows[0].inputToX11,'24/24');
    assert.equal(a.rows[0].x11ToInk,'16/16');
    assert.equal(a.rows[0].split,1);
    assert.equal(a.rows[0].compose,'4/4');
    assert.doesNotMatch(JSON.stringify(a.rows[0]),/readAt|clientX/);
});

test('no phase estimate is fabricated if the engine emits no hooks', () => {
    const a = fixture(null,true);
    a.frame(1);
    a.pointer('down',10,4,5);
    a.pointer('move',40,7,8);
    a.ink(7,8,true);
    a.frame(80);
    a.pointer('up',100,7,8);
    a.frame(150);
    a.tick(2600);
    const r = a.rows[0];
    assert.equal(r.matched,1);
    assert.equal(r.split,0);
    assert.equal(r.compose,'—');
    assert.equal(r.inputToX11,'—');
});

test('raw moves count toward X11 wait but never create an ink match', () => {
    const a = fixture(null,false);
    a.frame(1);
    a.pointer('down',10,4,5);
    a.pointer('move',40,0,0);
    a.setTime(60);
    a.probe.x11Read(null,null,20);
    a.ink(0,0,true);
    a.frame(80);
    a.pointer('up',100,0,0);
    a.frame(150);
    a.tick(2600);
    assert.equal(a.rows[0].x11Queue,'20/20');
    assert.equal(a.rows[0].split,0);
});

function dirty(a, t, dark, id = 4) {
    const width = 32, height = 30, stride = 136, address = 11;
    const heap = new Uint8Array(address + stride * height).fill(255);
    if (dark) {
        // Coordinates relative to screen origin (2,3): (7,8)->(5,5).
        for (const x of [5,6]) heap.fill(0,address+5*stride+x*4,address+5*stride+x*4+4);
    }
    a.setTime(t);
    a.probe.x11Pixels(heap, address, stride, id, 2, 3, width,height,stride*height);
}
test('splits matching backing pixels from X11 acceptance to compositor', () => {
    const a = fixture(null,true);
    assert.equal(a.probe.wantsX11Pixels(),false);
    a.frame(1);
    a.pointer('down',10,4,5);
    a.pointer('move',40,7,8);
    assert.equal(a.probe.wantsX11Pixels(),true);
    a.setTime(56); a.probe.x11Read(7,8,16);
    dirty(a,70,true);
    a.ink(7,8,true);
    a.frame(80);
    a.pointer('up',100,7,8);
    a.frame(150);
    a.tick(2600);
    const r = a.rows[0];
    assert.equal(r.x11Output,1);
    assert.equal(r.x11OutputAfterRead,1);
    assert.equal(r.inputToX11Output,'30/30');
    assert.equal(r.x11ReadToOutput,'14/14');
    assert.equal(r.x11OutputToInk,'10/10');
});

test('rejects a transient backing candidate and avoids publication of coordinates', () => {
    const a = fixture(null,true);
    a.frame(1);
    a.pointer('down',10,4,5);
    a.pointer('move',40,7,8);
    dirty(a,50,true);
    dirty(a,60,false);
    dirty(a,75,true);
    a.ink(7,8,true);
    a.frame(80);
    a.pointer('up',100,7,8);
    a.frame(150);
    a.tick(2600);
    const r = a.rows[0];
    assert.equal(r.inputToX11Output,'35/35');
    assert.equal(r.x11OutputToInk,'5/5');
    assert.equal(r.x11ReadToOutput,'—');
    assert.doesNotMatch(JSON.stringify(r),/x11At|x11Window|clientX/);
});

test('never claims pixels arrived when nothing remains after release', () => {
    const a = fixture(null,true);
    a.frame(1);
    a.pointer('down',10,4,5);
    a.pointer('move',40,7,8);
    dirty(a,50,true);
    a.ink(7,8,true);
    a.frame(80);
    a.pointer('up',100,7,8);
    a.ink(7,8,false);
    a.frame(150);
    a.tick(2600);
    assert.equal(a.rows[0].x11Output,0);
    assert.equal(a.rows[0].x11OutputToInk,'—');
});

test('slice trace is inactive outside a stroke; reports only contained windows without paths', () => {
    const a = fixture(null,false);
    a.frame(1); assert.equal(a.probe.sliceActive(),false);
    a.pointer('down',10,4,5); assert.equal(a.probe.sliceActive(),true);
    a.pointer('move',40,7,8); a.setTime(60); a.probe.x11Read(7,8,20);
    a.probe.runSlice(14,19,1200,500,1000,200,200,0,100,90,100);
    a.probe.runSlice(56,64,2000,900,1000,500,200,0,1000,900,90);
    a.probe.runSlice(66,72,2500,800,1000,400,200,200,2000,990,120);
    a.probe.runSlice(73,76,200,500,200,50,75,20,100,60,10);
    a.ink(7,8,true); a.frame(80); a.pointer('up',100,7,8);
    a.probe.runSlice(99,102,200,500,200,50,75,20,100,60,10);
    a.frame(150); a.tick(2600); assert.equal(a.probe.sliceActive(),false);
    const trace = a.rows[0].cpuSlices;
    assert.deepEqual(trace.readToInk,{windowMs:20,n:2,edges:1,runMs:[2.7,1.3,1.2],sysMs:[0.5,0.3,0.2],schedulerQuota:[2100,1050,130]});
    assert.deepEqual(trace.stroke.runMs,[5.9,2.7,3.2]);
    assert.equal(trace.stroke.edges,1); assert.equal(trace.dropped,0);
    assert.doesNotMatch(JSON.stringify(trace),/path|command|pointer/);
});

function pendingInk() {
    const a = fixture(null,false);
    a.frame(1);
    a.pointer('down',10,4,5);
    a.pointer('move',40,7,8);
    a.pointer('up',100,7,8);
    return a;
}
test('includes persistent ink first observed 900 ms after release', () => {
    const a = pendingInk();
    a.frame(150);
    a.tick(750);
    assert.equal(a.rows.length,0);
    a.ink(7,8,true);
    a.frame(1000);
    a.frame(2599);
    a.tick(2600);
    assert.equal(a.rows[0].draw,'960/960');
    assert.equal(a.rows[0].matched,1);
    assert.deepEqual(a.rows[0].observation,{stop:'window', targetMs:2500,
        postUpMs:2500, postUpFrames:3, unmatched:0, x11Matched:0});
});
test('separates observed frames with no ink from a lack of post-release frames', () => {
    const noInk = pendingInk(), noFrames = pendingInk();
    noInk.frame(1000);
    noInk.tick(2600);
    noFrames.tick(2600);
    for (const a of [noInk,noFrames]) {
        assert.equal(a.rows[0].matched,0);
        assert.equal(a.rows[0].observation.unmatched,1);
    }
    assert.equal(noInk.rows[0].observation.postUpFrames,1);
    assert.equal(noFrames.rows[0].observation.postUpFrames,0);
});
test('flags a truncated window and ignores frames past the deadline', () => {
    const a = pendingInk();
    a.pointer('down',1100,3,3);
    assert.equal(a.rows[0].observation.stop,'nextStroke');
    assert.equal(a.rows[0].observation.postUpMs,1000);
    const b = pendingInk();
    b.ink(7,8,true);
    b.frame(2700); // callback ran before a delayed timer
    b.tick(2702);
    assert.equal(b.rows[0].matched,0);
    assert.equal(b.rows[0].observation.postUpFrames,0);
});
