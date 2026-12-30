import test from 'node:test';
import assert from 'node:assert/strict';
import worker from '../src/worker.mjs';
import { SELECTORS } from '../src/selectors.mjs';
import { sha256HexOfCode, verifyRuntime } from '../src/verifier.mjs';

const SECRET = 'TEST_ALCHEMY_KEY_do_not_leak_12345';
const ORACLE = '0x1111111111111111111111111111111111111111';
const VAULT = '0x2222222222222222222222222222222222222222';
const AUTHORITY = '0x3333333333333333333333333333333333333333';
const IMPLEMENTATION = '0x4444444444444444444444444444444444444444';
const ACC761 = '0x5555555555555555555555555555555555555555';
const ACC871 = '0x6666666666666666666666666666666666666666';
const BALLET = '0xc82a59594560a3010f336ebe2e9cc4794dcd46cf';
const NFT = '0x0c06d6a17eb208a9bc7bd698eb6f22379209e3a4';
const DEED_ID = '0x0f33fe0857a45ce51343d69f5d8e7f91cf598bf3218722ff56fd2f2937eb24af';
const HISTORICAL_V1 = '0x5a82a37899219f58cbd21d7f1873554eb5a21bee';

const ENV = {
  ALCHEMY_API_KEY: SECRET,
  DEED_ORACLE_ADDRESS: ORACLE,
  DEED_VAULT_ADDRESS: VAULT,
  DEED_AUTHORITY_ADDRESS: AUTHORITY,
  DEED_IMPLEMENTATION_ADDRESS: IMPLEMENTATION,
  DEED_ACCOUNT_761: ACC761,
  DEED_ACCOUNT_871: ACC871,
};

const word = (n) => BigInt(n).toString(16).padStart(64, '0');
const addrWord = (a) => a.replace(/^0x/, '').toLowerCase().padStart(64, '0');
const boolWord = (b) => word(b ? 1 : 0);

function rpcStub(handler) {
  const original = globalThis.fetch;
  const calls = [];
  globalThis.fetch = async (url, init) => {
    const body = JSON.parse(init.body);
    calls.push({ url: String(url), method: body.method, params: body.params });
    const answer = handler(body.method, body.params, calls);
    if (answer && answer.rpcError) {
      return new Response(JSON.stringify({ jsonrpc: '2.0', id: 1, error: { message: answer.rpcError } }), { status: 200 });
    }
    return new Response(JSON.stringify({ jsonrpc: '2.0', id: 1, result: answer }), { status: 200 });
  };
  return { calls, restore: () => { globalThis.fetch = original; } };
}

function baseHandler(method, params) {
  if (method === 'eth_chainId') return '0x1';
  if (method === 'eth_blockNumber') return '0x19815be';
  if (method === 'eth_getBlockByNumber') return { number: params[0], timestamp: '0x6b350000' };
  if (method === 'eth_getCode') return '0x60006000';
  if (method === 'eth_call') {
    const to = params[0].to.toLowerCase();
    const data = params[0].data.toLowerCase();
    const selector = data.slice(0, 10);
    const arg0 = data.length >= 74 ? BigInt('0x' + data.slice(10, 74)) : null;
    if (to === '0x000000006551c19487814612e58fe06813775758') {
      if (selector !== SELECTORS.account) return '0x';
      const tokenId = Number(BigInt('0x' + data.slice(10 + 4 * 64, 10 + 5 * 64)));
      if (tokenId === 761) return '0x' + addrWord(ACC761);
      if (tokenId === 871) return '0x' + addrWord(ACC871);
      return '0x';
    }
    if (to === ORACLE) {
      if (selector === SELECTORS.owner || selector === SELECTORS.OWNER) return '0x' + addrWord(BALLET);
      if (selector === SELECTORS.TIER_COUNT) return '0x' + word(4);
      if (selector === SELECTORS.getTierFloorETH) return '0x' + word(arg0 === 0n ? 315n * 10n ** 18n : 22n * 10n ** 18n);
      if (selector === SELECTORS.getFloorPriceETH) return '0x' + word(315n * 10n ** 18n);
      if (selector === SELECTORS.getETHUSDPrice) return '0x' + word(1564n * 10n ** 18n);
      if (selector === SELECTORS.manualFloorMaxAge) return '0x' + word(604800);
      if (selector === SELECTORS.maxManualFloorNoTwap) return '0x' + word(500n * 10n ** 18n);
      if (selector === SELECTORS.chainlinkMaxAge) return '0x' + word(3600);
      if (selector === SELECTORS.twapSource) return '0x' + addrWord('0x0000000000000000000000000000000000000000');
      throw new Error('unexpected oracle call ' + selector);
    }
    if (to === AUTHORITY) {
      if (selector === SELECTORS.owner || selector === SELECTORS.controller) return '0x' + addrWord(BALLET);
      if (selector === SELECTORS.vault) return '0x' + addrWord(VAULT);
      if (selector === SELECTORS.implementation) return '0x' + addrWord(IMPLEMENTATION);
      if (selector === SELECTORS.deedHash) return '0x' + DEED_ID.slice(2);
      if (selector === SELECTORS.whaleLockId) return '0x' + word(1);
      if (selector === SELECTORS.locked || selector === SELECTORS.enforced || selector === SELECTORS.boundAccountApproved) return '0x' + boolWord(true);
      if (selector === SELECTORS.oracleFloorEth) return '0x' + word(315n * 10n ** 18n);
      if (selector === SELECTORS.boundAccount) return '0x' + addrWord(arg0 === 761n ? ACC761 : ACC871);
      throw new Error('unexpected authority call ' + selector);
    }
    if (to === VAULT) {
      if (selector === SELECTORS.owner || selector === SELECTORS.controller) return '0x' + addrWord(BALLET);
      if (selector === SELECTORS.deedAuthority) return '0x' + addrWord(AUTHORITY);
      if (selector === SELECTORS.oracle) return '0x' + addrWord(ORACLE);
      if (selector === SELECTORS.tokenIdToLockId) return '0x' + word(1);
      if (selector === SELECTORS.isMintingRightLocked) return '0x' + boolWord(true);
      throw new Error('unexpected vault call ' + selector);
    }
    if (to === ACC761 || to === ACC871) {
      const id = to === ACC761 ? 761 : 871;
      if (selector === SELECTORS.token) return '0x' + word(1) + addrWord(NFT) + word(id);
      if (selector === SELECTORS.deedAuthority) return '0x' + addrWord(AUTHORITY);
      if (selector === SELECTORS.deedSigner) return '0x' + addrWord(BALLET);
      if (selector === SELECTORS.deedSignerRevoked) return '0x' + boolWord(false);
      throw new Error('unexpected account call ' + selector);
    }
    throw new Error('unexpected eth_call to ' + to + ' selector ' + selector);
  }
  throw new Error('unexpected method ' + method);
}

test('/api/config is public, read-only, no secret and no RPC endpoint', async () => {
  const res = await worker.fetch(new Request('https://example.test/api/config'), ENV);
  assert.equal(res.status, 200);
  assert.equal(res.headers.get('cache-control'), 'no-store');
  const text = await res.text();
  assert.ok(!text.includes(SECRET));
  assert.ok(!text.includes('alchemy.com'));
  const body = JSON.parse(text);
  assert.equal(body.readOnly, true);
  assert.equal(body.financialStatus, 'HOLD');
  assert.equal(body.config.oracle.historicalOracleFallback, false);
  assert.equal(body.selectorsVerified, true);
  assert.equal(body.rpc.publicFallback, false);
});

test('non-GET is 405 with Allow GET and unknown routes are 404', async () => {
  const post = await worker.fetch(new Request('https://example.test/api/oracle', { method: 'POST' }), ENV);
  assert.equal(post.status, 405);
  assert.equal(post.headers.get('allow'), 'GET');
  const missing = await worker.fetch(new Request('https://example.test/api/nope'), ENV);
  assert.equal(missing.status, 404);
  assert.equal((await missing.json()).ok, false);
});

test('no Alchemy secret returns a structured retry state, never a public fallback', async () => {
  const env = { ...ENV, ALCHEMY_API_KEY: '', MAINNET_RPC_URL: 'https://ethereum-rpc.publicnode.com' };
  const res = await worker.fetch(new Request('https://example.test/api/readiness'), env);
  assert.equal(res.status, 503);
  const body = await res.json();
  assert.equal(body.state, 'retry');
  assert.match(body.error, /Alchemy RPC is not configured/);
});

test('/api/oracle reads the fresh tiered oracle and never the historical Oracle V1', async () => {
  const stub = rpcStub(baseHandler);
  try {
    const res = await worker.fetch(new Request('https://example.test/api/oracle?block=26744000'), ENV);
    assert.equal(res.status, 200);
    const text = await res.text();
    assert.ok(!text.includes(SECRET));
    assert.ok(!text.includes('alchemy.com'));
    const body = JSON.parse(text);
    assert.equal(body.block, 26744000);
    assert.equal(body.historicalOracleFallback, false);
    assert.equal(body.selectorsVerified, true);
    assert.equal(body.oracle.status, 'read');
    assert.equal(body.oracle.values.tier0FloorWei.value, '315000000000000000000');
    assert.equal(body.oracle.values.tier1FloorWei.value, '22000000000000000000');
    assert.equal(body.oracle.values.ethUsd.value, '1564');
    const targets = stub.calls.filter((c) => c.method === 'eth_call').map((c) => c.params[0].to.toLowerCase());
    assert.ok(targets.every((t) => t === ORACLE));
    assert.ok(!targets.includes(HISTORICAL_V1));
  } finally {
    stub.restore();
  }
});

test('missing fresh oracle is unavailable and does not fall back to Oracle V1', async () => {
  const stub = rpcStub(baseHandler);
  try {
    const env = { ...ENV };
    delete env.DEED_ORACLE_ADDRESS;
    const res = await worker.fetch(new Request('https://example.test/api/oracle'), env);
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.equal(body.oracle.status, 'unavailable');
    assert.match(body.oracle.reason, /historical Oracle V1 fallback is prohibited/);
    const targets = stub.calls.filter((c) => c.method === 'eth_call').map((c) => c.params[0].to.toLowerCase());
    assert.ok(!targets.includes(HISTORICAL_V1));
  } finally {
    stub.restore();
  }
});

test('failed oracle reads stay unavailable, never coerced to zero', async () => {
  const stub = rpcStub((method, params) => {
    if (method === 'eth_call') {
      const selector = params[0].data.slice(0, 10);
      if (selector === SELECTORS.getTierFloorETH && params[0].data.slice(10).startsWith(word(0))) {
        return { rpcError: 'execution reverted: Unavailable' };
      }
    }
    return baseHandler(method, params);
  });
  try {
    const res = await worker.fetch(new Request('https://example.test/api/oracle'), ENV);
    const body = await res.json();
    assert.equal(body.oracle.values.tier0FloorWei.status, 'unavailable');
    assert.equal(body.oracle.values.tier0FloorWei.value, null);
  } finally {
    stub.restore();
  }
});

test('/api/deeds binds both accounts and reports code and token metadata', async () => {
  const stub = rpcStub(baseHandler);
  try {
    const res = await worker.fetch(new Request('https://example.test/api/deeds?block=26744000'), ENV);
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.equal(body.deeds.accounts['761'].status, 'bound');
    assert.equal(body.deeds.accounts['871'].status, 'bound');
    assert.equal(body.deeds.accounts['761'].account, ACC761);
    assert.equal(body.deeds.accounts['761'].tokenBinding.status, 'pass');
    assert.equal(body.deeds.accounts['761'].deedSigner.value, BALLET);
    assert.equal(body.deeds.accounts['871'].tokenBinding.tokenId, '871');
  } finally {
    stub.restore();
  }
});

test('/api/activation verifies every independent link and signature approval', async () => {
  const stub = rpcStub(baseHandler);
  try {
    const res = await worker.fetch(new Request('https://example.test/api/activation?block=26744000'), ENV);
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.equal(body.activation.activationVerified, true);
    assert.ok(body.activation.checks.some((c) => c.name === 'independent signature approval for 761' && c.status === 'pass'));
    assert.ok(body.activation.checks.some((c) => c.name === 'authority.oracleFloorEth matches fresh oracle tier 0 (315 ETH)' && c.status === 'pass'));
  } finally {
    stub.restore();
  }
});

test('/api/activation fails closed when one check fails', async () => {
  const stub = rpcStub((method, params) => {
    if (method === 'eth_call') {
      const to = params[0].to.toLowerCase();
      const selector = params[0].data.slice(0, 10);
      if (to === ACC761 && selector === SELECTORS.deedSigner) return '0x' + addrWord('0x000000000000000000000000000000000000dEaD');
      if (to === AUTHORITY && selector === SELECTORS.oracleFloorEth) return '0x' + word(429n * 10n ** 16n);
    }
    return baseHandler(method, params);
  });
  try {
    const res = await worker.fetch(new Request('https://example.test/api/activation?block=26744000'), ENV);
    const body = await res.json();
    assert.equal(body.activation.activationVerified, false);
    assert.ok(body.activation.checks.some((c) => c.name === 'account 761 deedSigner is Ballet' && c.status === 'fail'));
    assert.ok(body.activation.checks.some((c) => c.status === 'fail'));
  } finally {
    stub.restore();
  }
});

test('/api/bytecode reports runtime hashes and mismatches without coercion', async () => {
  const stub = rpcStub(baseHandler);
  try {
    const res = await worker.fetch(new Request('https://example.test/api/bytecode?block=26744000'), ENV);
    assert.equal(res.status, 200);
    const text = await res.text();
    assert.ok(!text.includes(SECRET));
    const body = JSON.parse(text);
    assert.equal(body.bytecode.implementation.status, 'mismatch');
    assert.equal(body.bytecode.implementation.bytes, 4);
    assert.match(body.bytecode.implementation.sha256, /^[0-9a-f]{64}$/);
    assert.equal(body.bytecode.oracle.match, null);
  } finally {
    stub.restore();
  }
});

test('verifier treats empty code as not deployed and matches explicit short runtime', async () => {
  const empty = await verifyRuntime('X', '0x', 'a'.repeat(64), 1);
  assert.equal(empty.status, 'not-deployed');
  assert.equal(empty.match, null);
  const code = '0x60006000';
  const check = await verifyRuntime('X', code, 'a'.repeat(64), 4);
  assert.equal(check.status, 'mismatch');
  assert.equal(check.bytes, 4);
});

test('verifier masks immutable slots for the vault and authority runtime hashes', async () => {
  const size = 5217;
  const zeroCode = '0x' + '00'.repeat(size);
  const template = await sha256HexOfCode(zeroCode);
  const bytes = new Uint8Array(size);
  bytes.fill(0x11, 571, 603);
  bytes.fill(0x22, 1838, 1870);
  bytes.fill(0x33, 2679, 2711);
  const deployedHex = '0x' + Array.from(bytes).map((b) => b.toString(16).padStart(2, '0')).join('');
  const ok = await verifyRuntime('EWBUnmintedRightsVault', deployedHex, template.sha256, size);
  assert.equal(ok.status, 'verified');
  assert.equal(ok.match, true);
  assert.equal(ok.immutableRanges, 3);
  const bad = await verifyRuntime('EWBUnmintedRightsVault', deployedHex, 'f'.repeat(64), size);
  assert.equal(bad.match, false);
  // A changed byte outside the immutable ranges must fail the match.
  bytes[10] = 0xff;
  const corruptedHex = '0x' + Array.from(bytes).map((b) => b.toString(16).padStart(2, '0')).join('');
  const corrupted = await verifyRuntime('EWBUnmintedRightsVault', corruptedHex, template.sha256, size);
  assert.equal(corrupted.match, false);
});

test('RPC failure returns 503 retry and redacts the Alchemy key', async () => {
  const stub = rpcStub(() => ({ rpcError: 'HTTP 401 for key ' + SECRET }));
  try {
    const res = await worker.fetch(new Request('https://example.test/api/readiness'), ENV);
    assert.equal(res.status, 503);
    const text = await res.text();
    assert.ok(!text.includes(SECRET));
    assert.ok(!text.includes('alchemy.com'));
    const body = JSON.parse(text);
    assert.equal(body.state, 'retry');
  } finally {
    stub.restore();
  }
});
