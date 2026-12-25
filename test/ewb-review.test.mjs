import {readFile} from 'node:fs/promises';
import {webcrypto} from 'node:crypto';
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {verifyArtifact} from '../ewb-review.mjs';

test('accepts the exact original workflow artifact', async () => {
  const bytes = await readFile(new URL('../unsigned-review.json', import.meta.url));
  const artifact = await verifyArtifact(bytes, webcrypto);
  assert.equal(artifact.status, 'HOLD_UNTESTED');
});

test('rejects altered artifact bytes', async () => {
  const bytes = await readFile(new URL('../unsigned-review.json', import.meta.url));
  bytes[bytes.length - 2] ^= 1;
  await assert.rejects(verifyArtifact(bytes, webcrypto), /SHA-256 mismatch/);
});

test('simulation endpoint fails closed without contacting Tenderly', async () => {
  const source = await readFile(new URL('../functions/api/simulate.js', import.meta.url), 'utf8');
  const moduleUrl = `data:text/javascript;base64,${Buffer.from(source).toString('base64')}`;
  const {onRequestPost} = await import(moduleUrl);
  const response = await onRequestPost();
  assert.equal(response.status, 503);
  assert.equal((await response.json()).ok, false);
});
