const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const {createContext, runInContext} = require('node:vm');
const filename = require('../App/Web/st-jit/filename');
const mountpoint = '/d_drive';
const name = '作品.txt';
const guestPath = mountpoint + '/' + filename.encode(name);
const entry = (stamp, revision) => ({timestamp: stamp, mode: 32768, size: 8, revision});

async function test() {
    let guest = entry(100), host = entry(100, 'original'), failWrite = false;
    let writeCount = 0, hostBytes = 'original', tempBytes;
    const notices = [];
    const scope = createContext({
        BVNFilename: filename,
        URL,
        location: {href: 'http://127.0.0.1:12345/test/st-jit/player.html'},
        fetch: async () => ({status: 404}),
        loadFile() {}, createFile() {}, failArchiveSetup() {},
        btoa,
        FS: {isFile: m => m === 32768, isDir: () => false},
        MEMFS: {},
        Config: {hostFolderEnabled: true},
        setInterval() {}, clearTimeout() {}, setTimeout,
        document: {documentElement: {style: {setProperty() {}}}},
        startEmulator() {}, getHostFolderMount: () => mount,
        logHostFolderMessage() {},
        window: {addEventListener() {}, webkit: {messageHandlers: {bvn: {async postMessage(req) {
            if (req.op === 'hello') return {mount: 'test'};
            if (req.op === 'state') { notices.push(req.value); return; }
            assert.equal(req.path.join('/'), name);
            switch (req.op) {
            case 'stat': return {lastModified: host.timestamp, size: host.size, revision: host.revision};
            case 'begin':
                assert.equal(req.expected, 'original', 'compare against the host revision selected by FSFS');
                tempBytes = ''; return 'fixture';
            case 'chunk': tempBytes += Buffer.from(req.bytes, 'base64').toString(); return;
            case 'finish':
                if (failWrite) throw Error('Swift finish rejected');
                assert.equal(req.size, tempBytes.length);
                writeCount++;
                hostBytes = tempBytes;
                host = entry(400, 'persisted');
                return {lastModified: host.timestamp, size: host.size, revision: host.revision};
            default: throw Error('Unexpected operation: ' + req.op);
            }
        }}}}}
    });
    const load = name => runInContext(readFileSync(new URL('../App/Web/st-jit/' + name, 'file://' + __filename), 'utf8'), scope);
    load('fsfs.js');
    const fsfs = scope.installFSFS();
    const mount = {type: fsfs, mountpoint, opts: {}};
    const entries = value => ({entries: {[guestPath]: value}});
    fsfs.getLocalSet = () => entries(guest);
    fsfs.loadLocalEntry = () => ({...guest, contents: Buffer.from('new ink!')});
    mount.fsfsBaseline = fsfs.makeBaseline(entries(guest), entries(host));
    load('native.js');
    const handle = await scope.getHostFolderHandleForMount();
    fsfs.getRemoteSet = async () => ({...entries(host), handles: new Map([['.', handle]])});
    const flush = scope.window.BVNFlush;
    assert.equal((await flush()).ok, false, 'cannot confirm an unready mount');
    scope.startEmulator();
    guest = entry(200);
    host = entry(100, 'different-content-same-size-and-time');
    const conflict = await flush();
    assert.equal(conflict.ok, false);
    assert.match(conflict.error, /作品\.txt/);
    assert.equal(hostBytes, 'original');
    assert.equal(writeCount, 0);
    const sync = () => new Promise((resolve, reject) => fsfs.syncfs(mount, false,
        (error, result) => error ? reject(error) : resolve(result)));
    assert.equal((await sync()).conflicts.length, 1);
    scope.logHostFolderMessage('Host folder persist skipped 1 conflicting path', true);
    const visibleWarning = notices.at(-1);
    assert.match(visibleWarning, /反映できない/);
    scope.logHostFolderMessage('Synced D: folder', false);
    assert.equal(notices.at(-1), visibleWarning, 'automatic success must not hide a skipped path');
    assert.equal((await flush()).ok, false, 'automatic sync must not allow restart after a conflict');

    host = entry(100, 'original');
    failWrite = true;
    assert.equal((await flush()).ok, false, 'Swift rejection must block restart');
    assert.equal(hostBytes, 'original');
    assert.equal(writeCount, 0);
    failWrite = false;

    assert.deepEqual(JSON.parse(JSON.stringify(await flush())), {ok: true});
    assert.equal(hostBytes, 'new ink!');
    assert.equal(writeCount, 1, 'retry persisted the same outstanding guest change');

    const actualSync = mount.type.syncfs;
    mount.type.syncfs = (_, __, done) => done(null);
    assert.equal((await flush()).ok, false, 'missing reconciliation result is not success');
    mount.type.syncfs = actualSync;
    mount.fsfsPersistState = 'again';
    assert.equal((await flush()).ok, false, 'cannot restart while another automatic write is queued');
    mount.fsfsPersistState = 0;
    assert.equal((await flush()).ok, true);
}
test().then(() => console.log('D: flush regression tests passed'), error => { console.error(error); process.exitCode = 1; });
