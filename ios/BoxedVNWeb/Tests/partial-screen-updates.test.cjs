const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const {runInNewContext} = require('node:vm');
const {test} = require('node:test');
const script = readFileSync(require.resolve('../App/Web/st-jit/native.js'), 'utf8');

function setup(enabled) {
    const frames = [];
    let display, target, lost = false, fail = false;
    const context = {
        isContextLost: () => lost,
        putImageData(image, dx, dy, x, y, w, h) {
            if (fail) throw Error('canvas error');
            assert.equal(dx + dy, 0);
            frames.push([x,y,w,h]);
            const pixels = new Uint32Array(image.data.buffer);
            for (let row = y; row < y + h; row++) {
                const offset = row * image.width + x;
                display.set(pixels.subarray(offset, offset + w), offset);
            }
        }
    };
    function replace() { target = {width: 0, height: 0, getContext: () => context}; }
    replace();
    const original = (w,h,buffer,state) => {
        display = new Uint32Array(buffer.slice(0));
        Object.assign(target,{width:w,height:h});
        frames.push('full');
        if (state) Atomics.store(state,0,0);
    };
    const Module = {boxedwinePresentSoftwareFrame: original};
    runInNewContext(script, {
        URL, Module, location: {href: 'http://localhost/session/st-jit/player.html'+(enabled?'?partial-screen-updates=1':'')},
        document: {getElementById: () => target},
        ImageData: class { constructor(data,width,height) { Object.assign(this,{data,width,height}); } },
        fetch: async () => ({status:404}), loadFile() {}, createFile() {}, logHostFolderMessage() {}, startEmulator() {}, clearTimeout() {}, setTimeout() {},
        window: {addEventListener() {}, webkit: {messageHandlers: {bvn: {async postMessage() { return {}; }}}}}
    });
    return {frames, original, render: Module.boxedwinePresentSoftwareFrame,
        display: () => display, replace, lose: () => { lost = true; }, restore: () => { lost = false; },
        fail: () => { fail = true; }};
}

test('full-frame renderer remains the default', () => {
    const f = setup(false);
    assert.equal(f.render, f.original);
});

test('first frame is full, changed pixels stay exact, identical frames are skipped', () => {
    const f = setup(true);
    const state = new Int32Array(new SharedArrayBuffer(4));
    const pixels = new Uint32Array(24).fill(0xff890123);
    const emit = (p, w=6, h=4) => {
        Atomics.store(state, 0, 1);
        f.render(w,h,p.buffer,state);
        assert.equal(Atomics.load(state,0),0);
        assert.deepEqual(f.display(),p);
    };
    emit(pixels); emit(pixels);
    pixels[1] = 0x801f3217; pixels[14] = 0;
    emit(pixels); emit(pixels);
    const differentBuffer = pixels.slice();
    differentBuffer[23] = 0xffffffff;
    emit(differentBuffer);
    f.replace();
    emit(differentBuffer);
    const resized = differentBuffer.slice(0,8);
    emit(resized,4,2);
    f.lose(); emit(resized,4,2);
    f.restore(); emit(resized,4,2);
    f.fail(); resized[5]=0xee00aa55; emit(resized,4,2);
    emit(resized,4,2);
    assert.deepEqual(f.frames,['full',[1,0,2,3],[5,3,1,1],'full','full','full','full','full','full']);
});
