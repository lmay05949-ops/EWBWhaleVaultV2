import test from 'node:test';
import assert from 'node:assert/strict';
import { keccak256Hex } from '../src/keccak.mjs';

const VECTORS = {
  '': '0xc5d2460186f7233c927e7db2dcc703c0e500b653ca82273b7bfad8045d85a470',
  abc: '0x4e03657aea45a94fc7d47ba826c8d667c0d1e6e33a64a036ec44f58fa12d6c45',
  len0: '0xc5d2460186f7233c927e7db2dcc703c0e500b653ca82273b7bfad8045d85a470',
  len1: '0x3ac225168df54212a25c1c01fd35bebfea408fdac2e31ddd6f80a4bbf9a5f1cb',
  len55: '0xbb17c0a497f956eb60406de77632af5a598833dac1d41a5f171943dc6aaa519a',
  len64: '0x1036d73cc8350b0635393d79759b10488165e792073f84d4462e22edec243b92',
  len134: '0xe5de5653994e2fa6729d329b65b5f332dee942a7ea54515e173824c232a4ff91',
  len135: '0x34367dc248bbd832f4e3e69dfaac2f92638bd0bbd18f2912ba4ef454919cf446',
  len136: '0xa6c4d403279fe3e0af03729caada8374b5ca54d8065329a3ebcaeb4b60aa386e',
  len137: '0xd869f639c7046b4929fc92a4d988a8b22c55fbadb802c0c66ebcd484f1915f39',
  len138: '0x1bc23fce60d084dd8c158914b973ba98aeabe339fc692b5c0cfc930eb798db5e',
  len200: '0x96ea54061def936c4be90b518992fdc6f12f535068a256229aca54267b4d084d',
};

test('Keccak-256 known-answer vectors', () => {
  for (const [key, expected] of Object.entries(VECTORS)) {
    const input = key === 'abc' ? 'abc' : 'a'.repeat(Number(key.replace('len', '')) || 0);
    assert.equal(keccak256Hex(new TextEncoder().encode(input)), expected, key);
  }
});

test('padding boundaries around the 136-byte rate', () => {
  for (const n of [134, 135, 136, 137, 138, 200, 272, 273]) {
    const out = keccak256Hex(new TextEncoder().encode('a'.repeat(n)));
    assert.match(out, /^0x[0-9a-f]{64}$/);
  }
  const empty = keccak256Hex(new Uint8Array());
  assert.equal(empty, VECTORS.len0);
});
