import {readFile} from 'node:fs/promises';
import {webcrypto} from 'node:crypto';
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {ARTIFACT_SHA256, RPC_URL, reviewDeployment, rpcRequest, verifyArtifact} from '../ewb-review.mjs';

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

test('rejects an artifact with altered constructor addresses', async () => {
  const bytes = await readFile(new URL('../unsigned-review.json', import.meta.url));
  const payload = JSON.parse(bytes);
  payload.data = `${payload.data.slice(0, -1)}${payload.data.endsWith('0') ? '1' : '0'}`;
  const forgedDigest = Uint8Array.from(ARTIFACT_SHA256.match(/.{2}/g), value => Number.parseInt(value, 16)).buffer;
  await assert.rejects(
    verifyArtifact(Buffer.from(JSON.stringify(payload)), {subtle: {digest: async () => forgedDigest}}),
    /Artifact identity mismatch/
  );
});

test('simulates the exact deployment with read-only mainnet RPC calls', async () => {
  const bytes = await readFile(new URL('../unsigned-review.json', import.meta.url));
  const artifact = await verifyArtifact(bytes, webcrypto);
  const calls = [];
  const rpc = async (method, params) => {
    calls.push([method, params]);
    if (method === 'eth_chainId') return '0x1';
    if (method === 'eth_call') return '0x6000';
    return '0x5208';
  };
  const steps = [];
  const result = await reviewDeployment(artifact, rpc, (step, value) => steps.push([step, value]));

  assert.deepEqual(calls.map(([method]) => method), ['eth_chainId', 'eth_call', 'eth_estimateGas']);
  assert.deepEqual(calls[1][1][0], {
    from: artifact.fromAddress,
    data: artifact.data,
    value: '0x0'
  });
  assert.equal(calls[1][1][0].to, undefined);
  assert.equal(result.gas, '0x5208');
  assert.equal(steps.length, 3);
});

test('stops before simulation when the RPC reports a non-mainnet chain', async () => {
  const calls = [];
  await assert.rejects(
    reviewDeployment({fromAddress: '0x0', data: '0x00'}, async method => {
      calls.push(method);
      return '0x5';
    }),
    /Unsupported network/
  );
  assert.deepEqual(calls, ['eth_chainId']);
});

test('sends JSON-RPC directly to the configured public endpoint and surfaces RPC errors', async () => {
  let request;
  await assert.rejects(rpcRequest('eth_chainId', [], async (url, options) => {
    request = {url, options};
    return {
      ok: true,
      json: async () => ({jsonrpc: '2.0', id: 1, error: {message: 'upstream unavailable'}})
    };
  }), /upstream unavailable/);
  assert.equal(request.url, RPC_URL);
  assert.equal(request.options.method, 'POST');
  assert.equal(JSON.parse(request.options.body).method, 'eth_chainId');
});
