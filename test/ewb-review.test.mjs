import {readFile} from 'node:fs/promises';
import {webcrypto} from 'node:crypto';
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {Wallet} from 'ethers';
import {
  ARTIFACT_SHA256,
  BROADCAST_METHOD,
  RPC_URL,
  SIGN_METHOD,
  approvedSessionMethods,
  ensureFreshSimulation,
  requestSignOnly,
  requestBroadcast,
  reviewDeployment,
  rpcRequest,
  validateProjectId,
  validateWallet,
  verifyArtifact,
  verifySignedTransaction
} from '../ewb-review.mjs';

const PROJECT_ID = 'dd83e8154cb2207859f908450268a808';

test('accepts the exact original workflow artifact', async () => {
  const bytes = await readFile(new URL('../unsigned-review.json', import.meta.url));
  const artifact = await verifyArtifact(bytes, webcrypto);
  assert.equal(artifact.status, 'HOLD_UNTESTED');
});

test('validates the existing public WalletConnect project ID', () => {
  assert.equal(validateProjectId(PROJECT_ID), PROJECT_ID);
  assert.throws(() => validateProjectId('not-a-project-id'), /32 hexadecimal/);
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

test('simulates the exact deployment at one pinned block and prepares a fee-covered transaction', async () => {
  const bytes = await readFile(new URL('../unsigned-review.json', import.meta.url));
  const artifact = await verifyArtifact(bytes, webcrypto);
  const calls = [];
  const rpc = async (method, params) => {
    calls.push([method, params]);
    if (method === 'eth_chainId') return '0x1';
    if (method === 'eth_blockNumber') return '0x100';
    if (method === 'eth_call') return '0x6000';
    if (method === 'eth_estimateGas') return '0x5208';
    if (method === 'eth_gasPrice') return '0x2';
    if (method === 'eth_getBalance') return '0xffff';
    if (method === 'eth_getTransactionCount') return '0x3';
    throw new Error(`Unexpected RPC method ${method}`);
  };
  const steps = [];
  const result = await reviewDeployment(artifact, rpc, (step, value) => steps.push([step, value]));

  assert.deepEqual(calls.map(([method]) => method), [
    'eth_chainId', 'eth_blockNumber', 'eth_call', 'eth_estimateGas',
    'eth_gasPrice', 'eth_getBalance', 'eth_getTransactionCount'
  ]);
  assert.deepEqual(calls[2][1][0], {
    from: artifact.fromAddress, data: artifact.data, value: '0x0'
  });
  assert.equal(calls[2][1][1], '0x100');
  assert.equal(calls[3][1][1], '0x100');
  assert.equal(result.gas, '0x5208');
  assert.deepEqual(result.transaction, {
    from: artifact.fromAddress,
    data: artifact.data,
    value: '0x0',
    gas: '0x5208',
    gasPrice: '0x2',
    nonce: '0x3',
    chainId: '0x1'
  });
  assert.equal(result.estimatedCostWei, '42000');
  assert.equal(steps.length, 3);
});

test('stops before simulation when the RPC reports a non-mainnet chain', async () => {
  const calls = [];
  const bytes = await readFile(new URL('../unsigned-review.json', import.meta.url));
  const artifact = await verifyArtifact(bytes, webcrypto);
  await assert.rejects(
    reviewDeployment(artifact, async method => {
      calls.push(method);
      return '0x5';
    }),
    /Unsupported network/
  );
  assert.deepEqual(calls, ['eth_chainId']);
});

test('fails closed when deployment gas exceeds the pinned wallet balance', async () => {
  const bytes = await readFile(new URL('../unsigned-review.json', import.meta.url));
  const artifact = await verifyArtifact(bytes, webcrypto);
  const rpc = async method => ({
    eth_chainId: '0x1',
    eth_blockNumber: '0x100',
    eth_call: '0x6000',
    eth_estimateGas: '0x5208',
    eth_gasPrice: '0x2',
    eth_getBalance: '0x1',
    eth_getTransactionCount: '0x0'
  })[method];
  await assert.rejects(reviewDeployment(artifact, rpc), /lacks ETH/);
});

test('validates Mainnet account and reads approved session methods', async () => {
  const provider = {
    session: {namespaces: {eip155: {methods: [BROADCAST_METHOD, SIGN_METHOD]}}},
    request: async ({method}) => method === 'eth_chainId'
      ? '0x1'
      : ['0xc82a59594560a3010f336ebe2e9cc4794dcd46cf']
  };
  assert.deepEqual(approvedSessionMethods(provider), [BROADCAST_METHOD, SIGN_METHOD]);
  assert.equal((await validateWallet(provider)).toLowerCase(), '0xc82a59594560a3010f336ebe2e9cc4794dcd46cf');
  await assert.rejects(validateWallet({
    request: async ({method}) => method === 'eth_chainId' ? '0x5' : []
  }), /Ethereum Mainnet/);
});

test('does not request signing unless the wallet session approved the method', async () => {
  const calls = [];
  const provider = {
    session: {namespaces: {eip155: {methods: [BROADCAST_METHOD]}}},
    request: async request => calls.push(request)
  };
  await assert.rejects(requestSignOnly(provider, {}), /did not approve eth_signTransaction/);
  assert.deepEqual(calls, []);
});

test('requests only the approved transaction method and never broadcasts a sign-only result', async () => {
  const signer = Wallet.createRandom();
  const expected = {
    from: await signer.getAddress(),
    chainId: '0x1',
    to: null,
    value: '0x0',
    data: '0x6000',
    gas: '0x5208',
    gasPrice: '0x2',
    nonce: '0x3'
  };
  const raw = await signer.signTransaction({
    chainId: 1, nonce: 3, gasLimit: 21000, gasPrice: 2, to: null, value: 0, data: '0x6000'
  });
  const calls = [];
  const provider = {
    session: {namespaces: {eip155: {methods: [SIGN_METHOD, BROADCAST_METHOD]}}},
    request: async request => {
      calls.push(request);
      if (request.method === SIGN_METHOD) return raw;
      if (request.method === BROADCAST_METHOD) return '0x' + '1'.repeat(64);
      throw new Error(`Unexpected wallet method ${request.method}`);
    }
  };
  const verified = await requestSignOnly(provider, expected);
  assert.match(verified.hash, /^0x[0-9a-f]{64}$/i);
  assert.deepEqual(calls.map(call => call.method), [SIGN_METHOD]);

  await requestBroadcast(provider, expected);
  assert.deepEqual(calls.map(call => call.method), [SIGN_METHOD, BROADCAST_METHOD]);
});

test('verifies signed transaction account, chain, creation data, fee, gas and nonce', async () => {
  const signer = Wallet.createRandom();
  const transaction = {
    from: await signer.getAddress(),
    chainId: '0x1',
    to: null,
    value: '0x0',
    data: '0x6000',
    gas: '0x5208',
    gasPrice: '0x2',
    nonce: '0x3'
  };
  const raw = await signer.signTransaction({
    chainId: 1,
    nonce: 3,
    gasLimit: 21000,
    gasPrice: 2,
    to: null,
    value: 0,
    data: '0x6000'
  });
  const result = verifySignedTransaction(raw, transaction);
  assert.equal(result.from.toLowerCase(), transaction.from.toLowerCase());
  assert.match(result.hash, /^0x[0-9a-f]{64}$/i);
  assert.throws(
    () => verifySignedTransaction(raw, {...transaction, data: '0x6001'}),
    /does not match/
  );
});

test('session recovery invalidates stale snapshots by age and block distance', async () => {
  const fresh = {blockNumber: '0x10', simulatedAt: Date.now()};
  assert.equal(await ensureFreshSimulation(fresh, async () => '0x12'), true);
  assert.equal(await ensureFreshSimulation(fresh, async () => '0x13'), false);
  assert.equal(await ensureFreshSimulation({...fresh, simulatedAt: 0}, async () => '0x10'), false);
  assert.equal(await ensureFreshSimulation(undefined, async () => '0x10'), false);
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
