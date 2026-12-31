import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';

import worker from '../src/worker.mjs';
import { keccak256Hex } from '../src/keccak.mjs';
import {
  CREATION_BYTECODE_BYTES,
  CREATION_BYTECODE_HEX,
  CREATION_BYTECODE_SHA256,
} from '../src/adapter-bytecode.mjs';

const BALLET = '0xc82a59594560a3010f336ebe2e9cc4794dcd46cf';
const SECRET = 'TEST_ALCHEMY_KEY_do_not_leak_12345';
const ENV = { ALCHEMY_API_KEY: SECRET };
const OWNER_SELECTOR = '0x8da5cb5b';
const PROVIDER_SELECTOR = '0x' + keccak256Hex(new TextEncoder().encode('provider()')).slice(2, 10);

function addrWord(addr) {
  return addr.toLowerCase().replace(/^0x/, '').padStart(64, '0');
}

function mockRpc(handlers) {
  const calls = [];
  const original = globalThis.fetch;
  globalThis.fetch = async (url, init) => {
    const body = JSON.parse(init.body);
    calls.push({ url: String(url), method: body.method, params: body.params });
    const handler = handlers[body.method];
    if (!handler) throw new Error('unexpected RPC method ' + body.method);
    const result = typeof handler === 'function' ? handler(body.params) : handler;
    return new Response(JSON.stringify({ jsonrpc: '2.0', id: 1, result }), {
      status: 200,
      headers: { 'content-type': 'application/json' },
    });
  };
  return {
    calls,
    restore() {
      globalThis.fetch = original;
    },
  };
}

function jsonRequest(body) {
  return new Request('https://worker.example/api/broadcast', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify(body),
  });
}

test('recorded creation bytecode matches the adapter module', () => {
  const recorded = readFileSync(
    new URL('../../deploy/creation-bytecode/EWBLienSettlementAdapter.hex', import.meta.url),
    'utf8'
  )
    .replace(/\s+/g, '')
    .replace(/^0x/, '')
    .toLowerCase();
  const bytes = Buffer.from(recorded, 'hex');
  assert.equal(bytes.length, CREATION_BYTECODE_BYTES);
  assert.equal(CREATION_BYTECODE_HEX.replace(/^0x/, '').toLowerCase(), recorded);
  assert.equal(createHash('sha256').update(bytes).digest('hex'), CREATION_BYTECODE_SHA256);
});

test('known-answer selectors', () => {
  assert.equal(OWNER_SELECTOR, '0x8da5cb5b');
  assert.equal(PROVIDER_SELECTOR, '0x' + keccak256Hex(new TextEncoder().encode('provider()')).slice(2, 10));
  assert.match(PROVIDER_SELECTOR, /^0x[0-9a-f]{8}$/);
});

test('GET /api/config reports constants and hides the Alchemy key', async () => {
  const res = await worker.fetch(new Request('https://worker.example/api/config'), ENV);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.ok, true);
  assert.equal(body.chainId, 1);
  assert.equal(body.contract, 'EWBLienSettlementAdapter');
  assert.equal(body.sender, BALLET);
  assert.equal(body.creationBytecodeBytes, CREATION_BYTECODE_BYTES);
  assert.equal(body.constructorArgsAbiEncoded, '0x' + addrWord(BALLET));
  assert.equal(body.rpc.configured, true);
  assert.ok(!JSON.stringify(body).includes(SECRET));
  assert.ok(!JSON.stringify(body).includes('alchemy.com'));
});

test('GET /api/payload builds the CREATE at the live pending nonce', async () => {
  const rpc = mockRpc({
    eth_getTransactionCount: '0x2cc', // 716
    eth_gasPrice: '0x77359400',
  });
  try {
    const res = await worker.fetch(new Request('https://worker.example/api/payload'), ENV);
    assert.equal(res.status, 200);
    const text = await res.text();
    assert.ok(!text.includes(SECRET));
    const body = JSON.parse(text);
    assert.equal(body.ok, true);
    assert.equal(body.nonce, 716);
    assert.equal(body.sender, BALLET);
    assert.equal(body.to, null);
    assert.equal(body.value, '0x0');
    assert.equal(body.gasLimit, '0x1e8480');
    assert.equal(body.predictedAddress, '0x70878369fd32a215a988b33e30e4200bb4e58ed3');
    assert.equal(body.constructorArgsAbiEncoded, '0x' + addrWord(BALLET));
    assert.equal(body.data.length, 2 + CREATION_BYTECODE_BYTES * 2 + 64);
    assert.ok(body.data.endsWith(addrWord(BALLET)));
    assert.equal(rpc.calls[0].method, 'eth_getTransactionCount');
    assert.deepEqual(rpc.calls[0].params, [BALLET, 'pending']);
  } finally {
    rpc.restore();
  }
});

test('GET /api/payload falls back to a public mainnet RPC when no Alchemy key is set', async () => {
  const rpc = mockRpc({
    eth_getTransactionCount: '0x2cc',
    eth_gasPrice: '0x77359400',
  });
  try {
    const res = await worker.fetch(new Request('https://worker.example/api/payload'), {});
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.equal(body.ok, true);
    assert.equal(body.nonce, 716);
    assert.equal(rpc.calls[0].url, 'https://ethereum-rpc.publicnode.com');
  } finally {
    rpc.restore();
  }
});

test('GET /api/payload reports 502 when every RPC endpoint fails', async () => {
  const original = globalThis.fetch;
  globalThis.fetch = async () => new Response('down', { status: 503 });
  try {
    const res = await worker.fetch(new Request('https://worker.example/api/payload'), {});
    assert.equal(res.status, 502);
    const body = await res.json();
    assert.equal(body.ok, false);
    assert.match(body.error, /HTTP 503/);
  } finally {
    globalThis.fetch = original;
  }
});

test('POST /api/broadcast relays a signed raw transaction', async () => {
  const hash = '0x' + 'ab'.repeat(32);
  const rpc = mockRpc({ eth_sendRawTransaction: hash });
  try {
    const raw = '0x' + 'f8'.repeat(120);
    const res = await worker.fetch(jsonRequest({ signedTransaction: raw }), ENV);
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.equal(body.ok, true);
    assert.equal(body.transactionHash, hash);
    assert.match(body.etherscan, /^https:\/\/etherscan\.io\/tx\/0x/);
    assert.equal(rpc.calls[0].method, 'eth_sendRawTransaction');
    assert.deepEqual(rpc.calls[0].params, [raw]);
  } finally {
    rpc.restore();
  }
});

test('POST /api/broadcast rejects malformed input and wrong methods', async () => {
  const bad = await worker.fetch(jsonRequest({ signedTransaction: 'not-hex' }), ENV);
  assert.equal(bad.status, 400);
  const wrongMethod = await worker.fetch(new Request('https://worker.example/api/broadcast'), ENV);
  assert.equal(wrongMethod.status, 405);
  assert.equal(wrongMethod.headers.get('allow'), 'POST');
});

test('GET /api/receipt reports pending, then the deployed owner() and provider()', async () => {
  const hash = '0x' + 'cd'.repeat(32);
  const address = '0x70878369fd32a215a988b33e30e4200bb4e58ed3';
  let mined = false;
  const rpc = mockRpc({
    eth_getTransactionReceipt: () =>
      mined
        ? {
            status: '0x1',
            blockNumber: '0x1982f10',
            contractAddress: address,
            gasUsed: '0x1a2b3c',
            from: BALLET,
          }
        : null,
    eth_getCode: '0x' + '60'.repeat(6626),
    eth_call: (params) => '0x' + addrWord(BALLET),
  });
  try {
    const pending = await (
      await worker.fetch(new Request('https://worker.example/api/receipt?hash=' + hash), ENV)
    ).json();
    assert.equal(pending.ok, true);
    assert.equal(pending.pending, true);

    mined = true;
    const res = await worker.fetch(new Request('https://worker.example/api/receipt?hash=' + hash), ENV);
    const body = await res.json();
    assert.equal(body.ok, true);
    assert.equal(body.pending, false);
    assert.equal(body.status, 'success');
    assert.equal(body.contractAddress, address);
    assert.equal(body.deployed.address, address);
    assert.equal(body.deployed.codeBytes, 6626);
    assert.equal(body.deployed.ownerIsBallet, true);
    assert.equal(body.deployed.providerIsBallet, true);
    const callData = rpc.calls.filter((c) => c.method === 'eth_call').map((c) => c.params[0].data);
    assert.deepEqual(callData.sort(), [OWNER_SELECTOR, PROVIDER_SELECTOR].sort());
  } finally {
    rpc.restore();
  }
});

test('GET /api/receipt rejects a malformed hash', async () => {
  const res = await worker.fetch(new Request('https://worker.example/api/receipt?hash=0x1234'), ENV);
  assert.equal(res.status, 400);
});

test('GET / serves the deploy console and unknown routes answer 404', async () => {
  const page = await worker.fetch(new Request('https://worker.example/'), ENV);
  assert.equal(page.status, 200);
  assert.match(page.headers.get('content-type'), /text\/html/);
  const text = await page.text();
  assert.match(text, /Broadcast/);
  assert.match(text, /EWBLienSettlementAdapter deploy/);

  const missing = await worker.fetch(new Request('https://worker.example/api/nope'), ENV);
  assert.equal(missing.status, 404);

  const wrong = await worker.fetch(new Request('https://worker.example/', { method: 'POST' }), ENV);
  assert.equal(wrong.status, 405);
});
