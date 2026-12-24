const assert = require('node:assert/strict');
const {encode, decode, nameOK} = require('../App/Web/st-jit/filename');
assert.equal(encode('作品.txt'), '(_xE4_)(_xBD_)(_x9C_)(_xE5_)(_x93_)(_x81_).txt');
for (const name of ['ASCII.txt', '初回 の作品.sai2', '😀.png', 'a@b.', 'trailing '])
    assert.equal(decode(encode(name)), name);
for (const raw of ['..', '.', 'a/b', 'a\\b', 'file.link', '(_x2F_)', '(_x00_)', '(_xFF_)', '(_dot_)(_dot_)'])
    assert.throws(() => decode(raw));
assert.equal(nameOK('a(_xCA_).txt'), false);
console.log('D: filename encoding tests passed');
