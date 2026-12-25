const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const {runInNewContext} = require('node:vm');
const {test} = require('node:test');

const script = readFileSync(require.resolve('../App/Web/st-jit/native.js'), 'utf8');
const root = 'pilot-wine11.zip';
const path = 'http://127.0.0.1:12345/session/data/';
const fixture = Uint8Array.of(80, 75, 3, 4);

function setup(status) {
    const fetches = [], fallback = [], copies = [], installs = [];
    const scope = {
        URL, URLSearchParams, location: {href: 'http://127.0.0.1:12345/session/st-jit/player.html'},
        fetch: async url => { fetches.push(url); return {status, arrayBuffer: async () => fixture.buffer}; },
        loadFile: (prefix, name, done) => { fallback.push([prefix, name]); return Promise.resolve(done(fixture)); },
        createFile: (...args) => copies.push(args),
        failArchiveSetup: e => { throw e; },
        FS: {createDataFile: (...args) => installs.push(args)},
        clearTimeout, setTimeout,
        logHostFolderMessage() {}, startEmulator() {},
        window: {addEventListener() {}, webkit: {messageHandlers: {bvn: {async postMessage() { return {}; }}}}}
    };
    runInNewContext(script, scope);
    return {scope, fetches, fallback, copies, installs};
}

test('fetch the exact bundled archive once before the shell requests it, and install without copying', async () => {
    const {scope, fetches, fallback, copies, installs} = setup(200);
    assert.deepEqual(fetches, [path + root]);
    await scope.loadFile('/not-the-bundle/', root, () => {});
    assert.deepEqual(fallback, [['/not-the-bundle/', root]]);
    await scope.loadFile(path, root, data => scope.createFile('/', root, data));
    assert.equal(installs.length, 1);
    const [dir, name, data, read, write, canOwn] = installs[0];
    assert.deepEqual([dir, name, read, write, canOwn], ['/', root, true, true, true]);
    assert.equal(data.buffer, fixture.buffer);
    scope.createFile('/', 'viewport.zip', fixture);
    assert.deepEqual(copies, [['/', 'viewport.zip', fixture]]);
    assert.equal(fetches.length, 1);
});

test('use the shell loader on a failed prefetch', async () => {
    const {scope, fallback, installs} = setup(404);
    await scope.loadFile(path, root, data => scope.createFile('/', root, data));
    assert.deepEqual(fallback, [[path, root]]);
    assert.equal(installs[0][2], fixture);
});
