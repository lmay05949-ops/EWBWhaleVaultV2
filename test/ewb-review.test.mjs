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
  buildBufferedEnvelope,
  ensureFreshSimulation,
  prepareWalletApproval,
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

test('simulates the exact deployment at one pinned block and prepares a buffered EIP-1559 transaction', async () => {
  const bytes = await readFile(new URL('../unsigned-review.json', import.meta.url));
  const artifact = await verifyArtifact(bytes, webcrypto);
  const calls = [];
  const rpc = async (method, params) => {
    calls.push([method, params]);
    if (method === 'eth_chainId') return '0x1';
    if (method === 'eth_blockNumber') return '0x100';
    if (method === 'eth_call') return '0x6000';
    if (method === 'eth_estimateGas') return '0x5208';
    if (method === 'eth_getBlockByNumber') return {baseFeePerGas: '0x10'};
    if (method === 'eth_maxPriorityFeePerGas') return '0x2';
    if (method === 'eth_getBalance') return '0x100000000';
    if (method === 'eth_getTransactionCount') return '0x3';
    throw new Error(`Unexpected RPC method ${method}`);
  };
  const steps = [];
  const result = await reviewDeployment(artifact, rpc, (step, value) => steps.push([step, value]));

  assert.deepEqual(calls.map(([method]) => method), [
    'eth_chainId', 'eth_blockNumber', 'eth_call', 'eth_estimateGas',
    'eth_getBlockByNumber', 'eth_maxPriorityFeePerGas',
    'eth_getBalance', 'eth_getTransactionCount'
  ]);
  assert.deepEqual(calls[2][1][0], {
    from: artifact.fromAddress, data: artifact.data, value: '0x0'
  });
  assert.equal(calls[2][1][1], '0x100');
  assert.equal(calls[3][1][1], '0x100');
  assert.deepEqual(calls[4][1], ['pending', false]);
  assert.equal(calls[7][1][1], 'pending');
  assert.equal(result.gas, '0x5208');
  assert.equal(result.gasLimit, '0x249f0');
  assert.equal(result.estimatedGas, '0x5208');
  assert.equal(result.maxFeePerGas, '0x22');
  assert.equal(result.maxPriorityFeePerGas, '0x2');
  assert.deepEqual(result.transaction, {
    type: '0x2',
    chainId: '0x1',
    from: artifact.fromAddress,
    to: null,
    data: artifact.data,
    value: '0x0',
    nonce: '0x3',
    gas: '0x249f0',
    gasLimit: '0x249f0',
    estimatedGas: '0x5208',
    maxPriorityFeePerGas: '0x2',
    maxFeePerGas: '0x22'
  });
  assert.equal(result.estimatedCostWei, '5100000');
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
    eth_getBlockByNumber: {baseFeePerGas: '0x10'},
    eth_maxPriorityFeePerGas: '0x2',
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

test('passes the verified simulated deployment payload to the approved wallet method', async () => {
  const artifact = await verifyArtifact(
    await readFile(new URL('../unsigned-review.json', import.meta.url)), webcrypto
  );
  const rpc = async method => ({
    eth_chainId: '0x1',
    eth_blockNumber: '0x100',
    eth_call: '0x6000',
    eth_estimateGas: '0x5208',
    eth_getBlockByNumber: {baseFeePerGas: '0x10'},
    eth_maxPriorityFeePerGas: '0x2',
    eth_getBalance: '0x100000000',
    eth_getTransactionCount: '0x3'
  })[method];
  const calls = [];
  const provider = {
    session: {namespaces: {eip155: {methods: [SIGN_METHOD]}}},
    request: async request => {
      calls.push(request);
      if (request.method === 'eth_chainId') return '0x1';
      if (request.method === 'eth_accounts') return [artifact.fromAddress];
      if (request.method === SIGN_METHOD) return '0x00';
      throw new Error('Unexpected wallet request');
    }
  };
  const simulation = await reviewDeployment(artifact, rpc);
  const transaction = await prepareWalletApproval(provider, artifact.fromAddress.toLowerCase(), simulation, rpc);
  await assert.rejects(requestSignOnly(provider, transaction), /unparsable signed transaction/);
  const signRequest = calls.find(call => call.method === SIGN_METHOD);
  assert.equal(signRequest.params[0].data, artifact.data);
  assert.equal(signRequest.params[0].to, null);
  assert.equal(signRequest.params[0].type, '0x2');
  assert.equal(signRequest.params[0].gasPrice, undefined);
  assert.equal(signRequest.params[0].chainId, '0x1');
  assert.equal(calls.some(call => call.method === BROADCAST_METHOD), false);

  const stale = await prepareWalletApproval(provider, artifact.fromAddress.toLowerCase(), simulation, async () => '0x103');
  assert.equal(stale, null);
  await assert.rejects(
    prepareWalletApproval(provider, '0xwrong', simulation, rpc),
    /Wallet account changed/
  );
});

test('connect and approval controls pass the verified creation transaction to the wallet', async () => {
  const artifactBytes = await readFile(new URL('../unsigned-review.json', import.meta.url));
  const artifact = await verifyArtifact(artifactBytes, webcrypto);
  const elements = new Map();
  const element = id => {
    if (!elements.has(id)) elements.set(id, {
      textContent: '', disabled: false, hidden: false,
      handlers: {},
      addEventListener(type, handler) { this.handlers[type] = handler; },
      click() { if (!this.disabled) return this.handlers.click?.(); }
    });
    return elements.get(id);
  };
  const calls = [];
  let providerInitializations = 0;
  const provider = {
    connected: false,
    session: {namespaces: {eip155: {methods: [SIGN_METHOD]}}},
    on() {},
    async connect() { this.connected = true; },
    async disconnect() { this.connected = false; },
    async request(request) {
      calls.push(request);
      if (request.method === 'eth_chainId') return '0x1';
      if (request.method === 'eth_accounts') return [artifact.fromAddress];
      if (request.method === SIGN_METHOD) return '0x00';
      throw new Error('Unexpected wallet request');
    }
  };
  const results = {
    eth_chainId: '0x1', eth_blockNumber: '0x100', eth_call: '0x6000',
    eth_estimateGas: '0x5208', eth_getBlockByNumber: {baseFeePerGas: '0x10'},
    eth_maxPriorityFeePerGas: '0x2',
    eth_getBalance: '0x100000000', eth_getTransactionCount: '0x3'
  };
  const previous = {
    document: globalThis.document, window: globalThis.window, fetch: globalThis.fetch,
    testProvider: globalThis.__ewbTestProvider
  };
  try {
    globalThis.document = {getElementById: element};
    globalThis.window = {location: {origin: 'http://localhost'}, confirm: () => false};
    globalThis.__ewbTestProvider = {init: async () => {
      providerInitializations++;
      return provider;
    }};
    globalThis.fetch = async (url, options) => {
      if (url === './unsigned-review.json') {
        return {ok: true, arrayBuffer: async () => artifactBytes};
      }
      const {method} = JSON.parse(options.body);
      return {ok: true, json: async () => ({jsonrpc: '2.0', id: 1, result: results[method]})};
    };
    const source = (await readFile(new URL('../ewb-review.mjs', import.meta.url), 'utf8'))
      .replace("from 'ethers'", `from '${import.meta.resolve('ethers')}'`)
      .replace("const {default: EthereumProvider} = await import('@walletconnect/ethereum-provider');",
        'const EthereumProvider = globalThis.__ewbTestProvider;');
    await import(`data:text/javascript;base64,${Buffer.from(source).toString('base64')}`);
    for (let i = 0; i < 100 && element('connect-wallet').disabled; i++) {
      await new Promise(resolve => setTimeout(resolve, 5));
    }
    assert.equal(element('connect-wallet').disabled, false);
    await element('connect-wallet').click();
    assert.equal(providerInitializations, 1, 'connect reuses the initialized WalletConnect provider');
    assert.match(element('rpc-status').textContent, /deployment simulated/);
    assert.equal(element('sign-deployment').disabled, false);
    await element('sign-deployment').click();
    const request = calls.find(call => call.method === SIGN_METHOD);
    assert.deepEqual(request.params[0], {
      type: '0x2', chainId: '0x1', from: artifact.fromAddress, to: null,
      data: artifact.data, value: '0x0', nonce: '0x3',
      gas: '0x249f0', gasLimit: '0x249f0', estimatedGas: '0x5208',
      maxPriorityFeePerGas: '0x2', maxFeePerGas: '0x22'
    });
    assert.match(element('rpc-status').textContent, /unparsable signed transaction/);
    assert.equal(calls.some(call => call.method === BROADCAST_METHOD), false);
  } finally {
    globalThis.document = previous.document;
    globalThis.window = previous.window;
    globalThis.fetch = previous.fetch;
    globalThis.__ewbTestProvider = previous.testProvider;
  }
});

test('builds buffered EIP-1559 envelopes and rejects duplicate nonces or legacy gasPrice', () => {
  const seenNonces = new Set();
  const tx = {
    from: '0xc82a59594560a3010f336ebe2e9cc4794dcd46cf',
    to: '0x7048fdfa11f70b7f4cd08ba5e8f7f299dcb07529',
    data: '0x6000',
    value: '0x0'
  };
  const envelope = buildBufferedEnvelope({
    baseNonce: '0x3', index: 0, tx, estimatedGas: '0x5208',
    baseFeePerGas: '0x10', priorityFeePerGas: '0x2', seenNonces
  });
  assert.equal(envelope.type, '0x2');
  assert.equal(envelope.gasPrice, undefined);
  assert.equal(envelope.gasLimit, '0x249f0');
  assert.equal(envelope.estimatedGas, '0x5208');
  assert.equal(envelope.maxFeePerGas, '0x22');
  assert.throws(() => buildBufferedEnvelope({
    baseNonce: '0x3', index: 0, tx, estimatedGas: '0x5208',
    baseFeePerGas: '0x10', priorityFeePerGas: '0x2', seenNonces
  }), /Duplicate nonce/);
  assert.throws(() => buildBufferedEnvelope({
    baseNonce: '0x4', index: 0, tx: {...tx, gasPrice: '0x2'}, estimatedGas: '0x5208',
    baseFeePerGas: '0x10', priorityFeePerGas: '0x2', seenNonces: new Set()
  }), /gasPrice/);
});

test('rounds buffered gas upward and records the ceiling decision before rejection', () => {
  const tx = {
    from: '0xc82a59594560a3010f336ebe2e9cc4794dcd46cf',
    to: null,
    data: '0x6000',
    value: '0x0'
  };
  const rounded = buildBufferedEnvelope({
    baseNonce: '0x0', index: 0, tx, estimatedGas: 1001n,
    baseFeePerGas: 1n, priorityFeePerGas: 1n,
    bufferBps: 12500n, minGas: 0n, maxGas: 1000000n
  });
  assert.equal(rounded.gasLimit, '0x4e4');
  assert.throws(() => buildBufferedEnvelope({
    baseNonce: '0x0', index: 0, tx, estimatedGas: 1234567n,
    baseFeePerGas: 1n, priorityFeePerGas: 1n,
    bufferBps: 12500n, minGas: 150000n, maxGas: 1500000n
  }), (error) => {
    assert.match(error.message, /estimatedGas=1234567/);
    assert.match(error.message, /bufferedGas=1543209/);
    assert.match(error.message, /maxGasCeiling=1500000/);
    assert.match(error.message, /selectedGasLimit=1500000/);
    assert.equal(error.gas.estimatedGas, '1234567');
    assert.equal(error.gas.bufferedGas, '1543209');
    assert.equal(error.gas.maxGasCeiling, '1500000');
    assert.equal(error.gas.selectedGasLimit, '1500000');
    return true;
  });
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
  await assert.rejects(
    rpcRequest('eth_call', [], async () => { throw new Error('network unavailable'); }),
    /Ethereum Mainnet RPC eth_call could not be reached: network unavailable/
  );
});
