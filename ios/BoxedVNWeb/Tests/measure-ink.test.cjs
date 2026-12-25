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
    a.tick(800);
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
    a.tick(800);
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
    a.tick(800);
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
    a.tick(800);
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
    a.tick(800);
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
    a.tick(800);
    assert.equal(a.rows[0].x11Queue,'20/20');
    assert.equal(a.rows[0].split,0);
});
