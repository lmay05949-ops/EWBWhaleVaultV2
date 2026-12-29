import {Transaction} from 'ethers';

export const ARTIFACT_SHA256 = '6435afc798d47daa60c9d33f932055c2c5a3faa955705c51825f2c81375d61df';
export const RPC_URL = 'https://ethereum-rpc.publicnode.com';
export const REOWN_PROJECT_ID = 'dd83e8154cb2207859f908450268a808';
export const COMMIT = 'c51c8f0d92b2c4898fca4eb6c22a50a898deeff9';
export const WALLET = '0xc82a59594560a3010f336ebe2e9cc4794dcd46cf';
export const SIGN_METHOD = 'eth_signTransaction';
export const BROADCAST_METHOD = 'eth_sendTransaction';
const CHAIN_ID = '0x1';
const STALE_AFTER_MS = 60_000;
const MAX_STALE_BLOCKS = 2n;
const DEFAULT_GAS_BUFFER_BPS = 13500n;
const DEFAULT_MIN_GAS_LIMIT = 150000n;
// Reviewed against the measured 1,319,634 deployment estimate: 135% buffered
// (rounded up) is 1,781,506, leaving 218,494 headroom below this ceiling.
const DEFAULT_MAX_GAS_LIMIT = 2000000n;
const FALLBACK_PRIORITY_FEE_WEI = 1_500_000_000n;

export function validateProjectId(projectId) {
  if (typeof projectId !== 'string' || !/^[0-9a-f]{32}$/i.test(projectId)) {
    throw new Error('WalletConnect project ID must be 32 hexadecimal characters');
  }
  return projectId;
}

export async function verifyArtifact(bytes, cryptoApi = globalThis.crypto) {
  const hash = await cryptoApi.subtle.digest('SHA-256', bytes);
  const digest = Array.from(new Uint8Array(hash), byte => byte.toString(16).padStart(2, '0')).join('');
  if (digest !== ARTIFACT_SHA256) throw new Error('Artifact SHA-256 mismatch');
  const payload = JSON.parse(new TextDecoder().decode(bytes));
  const constructorArgs = WALLET.slice(2).padStart(64, '0').repeat(2);
  if (payload.chainId !== 1 || payload.fromAddress?.toLowerCase() !== WALLET ||
      payload.to !== null || payload.value !== '0' || payload.status !== 'HOLD_UNTESTED' ||
      !/^[0-9a-f]{40}$/i.test(String(payload.commit || '')) || payload.commit !== COMMIT ||
      typeof payload.data !== 'string' || !/^0x60[0-9a-f]{2}/i.test(payload.data) ||
      !/^0x(?:[0-9a-f]{2})+$/i.test(payload.data) ||
      payload.data.length <= 2 + constructorArgs.length ||
      !payload.data.toLowerCase().endsWith(constructorArgs)) {
    throw new Error('Artifact identity mismatch');
  }
  return payload;
}

export async function rpcRequest(method, params, fetchImpl = globalThis.fetch) {
  let response;
  try {
    response = await fetchImpl(RPC_URL, {
      method: 'POST',
      headers: {'Content-Type': 'application/json'},
      body: JSON.stringify({jsonrpc: '2.0', id: 1, method, params}),
      signal: AbortSignal.timeout(20_000)
    });
  } catch (error) {
    throw new Error(`Ethereum Mainnet RPC ${method} could not be reached: ${error.message}`, {cause: error});
  }
  if (!response.ok) throw new Error(`Ethereum RPC HTTP ${response.status}`);
  const payload = await response.json();
  if (payload.jsonrpc !== '2.0' || payload.id !== 1) throw new Error('Invalid Ethereum RPC response');
  if (payload.error) {
    throw new Error(`Ethereum RPC ${method} failed: ${payload.error.message || 'unknown error'}`);
  }
  return payload.result;
}

function quantity(value, label) {
  if (typeof value !== 'string' || !/^0x[0-9a-f]+$/i.test(value)) {
    throw new Error(`Ethereum RPC returned an invalid ${label}`);
  }
  return BigInt(value);
}

function weiValue(value, label) {
  if (typeof value === 'bigint') {
    if (value < 0n) throw new Error(`Invalid ${label}`);
    return value;
  }
  if (typeof value === 'number') {
    if (!Number.isSafeInteger(value) || value < 0) throw new Error(`Invalid ${label}`);
    return BigInt(value);
  }
  if (typeof value === 'string') {
    if (/^0x[0-9a-f]+$/i.test(value)) return BigInt(value);
    if (/^\d+$/.test(value)) return BigInt(value);
  }
  throw new Error(`Invalid ${label}`);
}

function hexQuantity(value) {
  return `0x${BigInt(value).toString(16)}`;
}

export function validateEip1559Envelope(envelope) {
  if (!envelope || typeof envelope !== 'object') throw new Error('Missing EIP-1559 envelope');
  if (envelope.gasPrice !== undefined) {
    throw new Error('Legacy gasPrice must not be present on an EIP-1559 envelope');
  }
  if (envelope.type !== '0x2') throw new Error('Envelope must be EIP-1559 type 0x2');
  if (envelope.chainId !== '0x1' && envelope.chainId !== 1 && envelope.chainId !== 1n) {
    throw new Error('Envelope must target Ethereum Mainnet (chain ID 1)');
  }
  if (typeof envelope.from !== 'string' || !/^0x[0-9a-f]{40}$/i.test(envelope.from)) {
    throw new Error('Envelope sender is not a 0x address');
  }
  if (envelope.to !== null && envelope.to !== undefined &&
      (typeof envelope.to !== 'string' || !/^0x[0-9a-f]{40}$/i.test(envelope.to))) {
    throw new Error('Envelope recipient is not a 0x address');
  }
  if (typeof envelope.data !== 'string' || !/^0x[0-9a-fA-F]*$/.test(envelope.data)) {
    throw new Error('Envelope data is not 0x hex');
  }
  const value = weiValue(envelope.value, 'transaction value');
  if (value < 0n) throw new Error('Transaction value must not be negative');
  quantity(envelope.nonce, 'transaction nonce');
  const gas = quantity(envelope.gasLimit, 'gas limit');
  if (envelope.gas !== undefined && quantity(envelope.gas, 'gas') !== gas) {
    throw new Error('Envelope gas and gasLimit differ');
  }
  if (gas <= 0n) throw new Error('Gas limit must be positive');
  const tip = quantity(envelope.maxPriorityFeePerGas, 'priority fee');
  const maxFee = quantity(envelope.maxFeePerGas, 'max fee');
  if (tip <= 0n) throw new Error('Priority fee must be positive');
  if (maxFee < tip) throw new Error('maxFeePerGas is below maxPriorityFeePerGas');
  if (envelope.estimatedGas !== undefined) {
    const estimate = weiValue(envelope.estimatedGas, 'gas estimate');
    if (estimate <= 0n) throw new Error('Estimated gas must be positive');
    if (gas * 4n < estimate * 5n) {
      throw new Error('Gas limit has less than 25% headroom over the estimate');
    }
  }
  return envelope;
}

export function buildBufferedEnvelope({
  baseNonce,
  index,
  tx,
  estimatedGas,
  baseFeePerGas,
  priorityFeePerGas,
  bufferBps = DEFAULT_GAS_BUFFER_BPS,
  minGas = DEFAULT_MIN_GAS_LIMIT,
  maxGas = DEFAULT_MAX_GAS_LIMIT,
  seenNonces = new Set(),
}) {
  if (typeof process !== 'undefined' && process.env && process.env.PUBLISH_BATCH === 'true') {
    throw new Error('Refusing to emit batch while PUBLISH_BATCH=true');
  }
  if (!tx || typeof tx !== 'object') throw new Error('Missing transaction request');
  if (typeof tx.from !== 'string' || !/^0x[0-9a-f]{40}$/i.test(tx.from)) {
    throw new Error('Transaction sender is not a 0x address');
  }
  if (tx.to !== undefined && tx.to !== null &&
      (typeof tx.to !== 'string' || !/^0x[0-9a-f]{40}$/i.test(tx.to))) {
    throw new Error('Transaction recipient is not a 0x address');
  }
  if (tx.gasPrice !== undefined) {
    throw new Error('Legacy gasPrice must not be present on an EIP-1559 envelope');
  }
  if (tx.data !== undefined && (typeof tx.data !== 'string' || !/^0x[0-9a-fA-F]*$/.test(tx.data))) {
    throw new Error('Transaction data is not 0x hex');
  }
  const nonce = weiValue(baseNonce, 'base nonce') + weiValue(index, 'nonce index');
  if (seenNonces.has(nonce)) {
    throw new Error(`Duplicate nonce detected in queue: ${nonce}`);
  }
  seenNonces.add(nonce);

  const est = weiValue(estimatedGas, 'gas estimate');
  if (est <= 0n) {
    throw new Error('Invalid eth_estimateGas result');
  }
  const buffer = weiValue(bufferBps, 'gas buffer bps');
  if (buffer < 12500n) throw new Error('Gas buffer must provide at least 25% headroom');
  // Round the buffered gas upward; never under-allocate due to integer truncation.
  const buffered = (est * buffer + 9999n) / 10000n;
  const floor = weiValue(minGas, 'minimum gas limit');
  const ceiling = weiValue(maxGas, 'maximum gas limit');
  if (ceiling < floor) throw new Error('maxGas is below minGas');
  const gasLimit = buffered < floor ? floor : buffered > ceiling ? ceiling : buffered;
  const gasDetails = {
    estimatedGas: est.toString(),
    bufferedGas: buffered.toString(),
    floorGasLimit: floor.toString(),
    maxGasCeiling: ceiling.toString(),
    selectedGasLimit: gasLimit.toString(),
  };
  if (gasLimit * 4n < est * 5n) {
    const error = new Error(
      'Gas limit has less than 25% headroom over the estimate ' +
      `(estimatedGas=${gasDetails.estimatedGas}, bufferedGas=${gasDetails.bufferedGas}, ` +
      `maxGasCeiling=${gasDetails.maxGasCeiling}, selectedGasLimit=${gasDetails.selectedGasLimit})`
    );
    error.gas = gasDetails;
    throw error;
  }

  const baseFee = weiValue(baseFeePerGas, 'base fee');
  const tip = weiValue(priorityFeePerGas, 'priority fee');
  if (baseFee <= 0n) throw new Error('Base fee must be positive');
  if (tip <= 0n) throw new Error('Priority fee must be positive');
  const maxFeePerGas = baseFee * 2n + tip;
  if (maxFeePerGas < tip) throw new Error('maxFeePerGas is below maxPriorityFeePerGas');
  const valueWei = weiValue(tx.value ?? '0x0', 'transaction value');
  const chainId = tx.chainId === undefined ? CHAIN_ID :
    (tx.chainId === 1 || tx.chainId === 1n ? CHAIN_ID : tx.chainId);

  return validateEip1559Envelope({
    type: '0x2',
    chainId,
    from: tx.from,
    to: tx.to ?? null,
    data: tx.data ?? '0x',
    value: hexQuantity(valueWei),
    nonce: hexQuantity(nonce),
    gas: hexQuantity(gasLimit),
    gasLimit: hexQuantity(gasLimit),
    estimatedGas: hexQuantity(est),
    maxPriorityFeePerGas: hexQuantity(tip),
    maxFeePerGas: hexQuantity(maxFeePerGas),
  });
}

async function pendingFeeFields(rpc) {
  const pendingBlock = await rpc('eth_getBlockByNumber', ['pending', false]);
  if (!pendingBlock || typeof pendingBlock !== 'object') {
    throw new Error('Pending block header unavailable');
  }
  const baseFeePerGas = quantity(pendingBlock.baseFeePerGas, 'pending base fee');
  let priorityFeePerGas;
  try {
    priorityFeePerGas = quantity(await rpc('eth_maxPriorityFeePerGas', []), 'priority fee');
    if (priorityFeePerGas <= 0n) priorityFeePerGas = FALLBACK_PRIORITY_FEE_WEI;
  } catch {
    priorityFeePerGas = FALLBACK_PRIORITY_FEE_WEI;
  }
  if (baseFeePerGas <= 0n || priorityFeePerGas <= 0n) {
    throw new Error('Invalid EIP-1559 fee fields');
  }
  return {
    baseFeePerGas: hexQuantity(baseFeePerGas),
    priorityFeePerGas: hexQuantity(priorityFeePerGas)
  };
}

export async function reviewDeployment(artifact, rpc = rpcRequest, onStep = () => {}) {
  if (artifact.fromAddress?.toLowerCase() !== WALLET || artifact.to !== null ||
      artifact.value !== '0' || typeof artifact.data !== 'string') {
    throw new Error('Deployment transaction identity mismatch');
  }
  const chainId = await rpc('eth_chainId', []);
  onStep('chainId', chainId);
  if (chainId !== CHAIN_ID) throw new Error(`Unsupported network (chain ${chainId})`);

  const blockNumber = await rpc('eth_blockNumber', []);
  if (!/^0x[0-9a-f]+$/i.test(blockNumber)) throw new Error('Invalid Mainnet block number');
  const tx = {from: artifact.fromAddress, data: artifact.data, value: '0x0'};
  const returnedCode = await rpc('eth_call', [tx, blockNumber]);
  if (typeof returnedCode !== 'string' || !/^0x(?:[0-9a-f]{2})+$/i.test(returnedCode)) {
    throw new Error('Deployment simulation returned no runtime bytecode');
  }
  onStep('call', returnedCode);

  const gas = await rpc('eth_estimateGas', [tx, blockNumber]);
  const estimatedGas = quantity(gas, 'gas estimate');
  if (estimatedGas === 0n) throw new Error('Invalid gas estimate');
  onStep('gas', gas);

  const fees = await pendingFeeFields(rpc);
  const [balance, nonce] = await Promise.all([
    rpc('eth_getBalance', [artifact.fromAddress, blockNumber]),
    rpc('eth_getTransactionCount', [artifact.fromAddress, 'pending'])
  ]);
  const balanceWei = quantity(balance, 'wallet balance');
  const txNonce = quantity(nonce, 'transaction nonce');
  if (txNonce > BigInt(Number.MAX_SAFE_INTEGER)) throw new Error('Invalid transaction nonce');
  const envelope = buildBufferedEnvelope({
    baseNonce: txNonce,
    index: 0,
    tx: {from: artifact.fromAddress, to: null, data: artifact.data, value: '0x0'},
    estimatedGas,
    baseFeePerGas: fees.baseFeePerGas,
    priorityFeePerGas: fees.priorityFeePerGas
  });
  const gasLimit = BigInt(envelope.gasLimit);
  const maxFeePerGas = BigInt(envelope.maxFeePerGas);
  const estimatedCostWei = gasLimit * maxFeePerGas;
  if (balanceWei < estimatedCostWei) throw new Error('Wallet lacks ETH for estimated deployment gas');

  return {
    blockNumber,
    returnedCode,
    gas,
    gasLimit: envelope.gasLimit,
    estimatedGas: envelope.estimatedGas,
    maxFeePerGas: envelope.maxFeePerGas,
    maxPriorityFeePerGas: envelope.maxPriorityFeePerGas,
    estimatedCostWei: estimatedCostWei.toString(),
    transaction: envelope,
    simulatedAt: Date.now()
  };
}

export function approvedSessionMethods(provider) {
  const namespaces = provider?.session?.namespaces;
  if (!namespaces || typeof namespaces !== 'object') return [];
  return Object.values(namespaces).flatMap(namespace =>
    Array.isArray(namespace?.methods) ? namespace.methods : []
  );
}

export async function validateWallet(provider) {
  if (!provider || typeof provider.request !== 'function') {
    throw new Error('WalletConnect session is not connected');
  }
  const [chainId, accounts] = await Promise.all([
    provider.request({method: 'eth_chainId'}),
    provider.request({method: 'eth_accounts'})
  ]);
  if (chainId !== CHAIN_ID) throw new Error('Connect Ballet to Ethereum Mainnet (chain ID 1)');
  if (!Array.isArray(accounts) || accounts[0]?.toLowerCase() !== WALLET) {
    throw new Error(`Connected wallet must be ${WALLET}`);
  }
  return accounts[0];
}

export async function ensureFreshSimulation(simulation, rpc = rpcRequest) {
  if (!simulation || Date.now() - simulation.simulatedAt > STALE_AFTER_MS) return false;
  const currentBlock = quantity(await rpc('eth_blockNumber', []), 'current block');
  const snapshotBlock = quantity(simulation.blockNumber, 'simulation block');
  return currentBlock <= snapshotBlock + MAX_STALE_BLOCKS;
}

export async function prepareWalletApproval(provider, validatedAccount, simulation, rpc = rpcRequest) {
  const account = await validateWallet(provider);
  if (account.toLowerCase() !== validatedAccount) {
    throw new Error('Wallet account changed; validate and simulate again');
  }
  return await ensureFreshSimulation(simulation, rpc) ? simulation.transaction : null;
}

export function verifySignedTransaction(raw, expected, transactionParser = Transaction.from) {
  if (typeof raw !== 'string' || !/^0x(?:[0-9a-f]{2})+$/i.test(raw)) {
    throw new Error('Wallet returned malformed signed transaction data');
  }
  let transaction;
  try {
    transaction = transactionParser(raw);
  } catch {
    throw new Error('Wallet returned an unparsable signed transaction');
  }
  const expectedGas = BigInt(expected.gasLimit ?? expected.gas);
  const expectedTo = expected.to ?? null;
  const hasEip1559 = expected.maxFeePerGas !== undefined || expected.maxPriorityFeePerGas !== undefined;
  const feeMismatch = hasEip1559
    ? (transaction.type !== 2 ||
       transaction.maxFeePerGas !== BigInt(expected.maxFeePerGas) ||
       transaction.maxPriorityFeePerGas !== BigInt(expected.maxPriorityFeePerGas))
    : transaction.gasPrice !== BigInt(expected.gasPrice);
  if (!transaction.signature ||
      transaction.from?.toLowerCase() !== expected.from.toLowerCase() ||
      transaction.chainId !== 1n ||
      (transaction.to ?? null) !== expectedTo ||
      transaction.value !== 0n ||
      transaction.data.toLowerCase() !== expected.data.toLowerCase() ||
      transaction.gasLimit !== expectedGas ||
      feeMismatch ||
      transaction.nonce !== Number(BigInt(expected.nonce))) {
    throw new Error('Signed transaction does not match the reviewed deployment');
  }
  return {hash: transaction.hash, from: transaction.from};
}

export async function requestSignOnly(provider, transaction) {
  if (!approvedSessionMethods(provider).includes(SIGN_METHOD)) {
    throw new Error('This wallet session did not approve eth_signTransaction');
  }
  const raw = await provider.request({method: SIGN_METHOD, params: [transaction]});
  return verifySignedTransaction(raw, transaction);
}

export async function requestBroadcast(provider, transaction) {
  if (!approvedSessionMethods(provider).includes(BROADCAST_METHOD)) {
    throw new Error('This wallet session did not approve eth_sendTransaction');
  }
  return provider.request({method: BROADCAST_METHOD, params: [transaction]});
}

async function withTimeout(promise, milliseconds, message) {
  let timer;
  try {
    return await Promise.race([
      promise,
      new Promise((_, reject) => { timer = setTimeout(() => reject(new Error(message)), milliseconds); })
    ]);
  } finally {
    clearTimeout(timer);
  }
}

async function createWalletProvider() {
  const configuredId = window.EWB_WALLETCONNECT_PROJECT_ID || REOWN_PROJECT_ID;
  const projectId = validateProjectId(configuredId);
  const {default: EthereumProvider} = await import('@walletconnect/ethereum-provider');
  return withTimeout(EthereumProvider.init({
    projectId,
    chains: [1],
    showQrModal: true,
    methods: [BROADCAST_METHOD],
    optionalMethods: [SIGN_METHOD],
    events: ['accountsChanged', 'chainChanged'],
    metadata: {
      name: 'EWB Deployment Review',
      description: 'Review the pinned EWB deployment transaction',
      url: window.location.origin,
      icons: []
    }
  }), 20_000, 'WalletConnect initialization timed out; check your network connection and retry');
}

if (typeof document !== 'undefined') {
  const el = id => document.getElementById(id);
  const status = el('rpc-status');
  const connectButton = el('connect-wallet');
  const validateButton = el('validate-wallet');
  const simulateButton = el('simulate-deployment');
  const signButton = el('sign-deployment');
  const floatingSignButton = el('floating-sign');
  const broadcastButton = el('broadcast-deployment');
  const broadcastWarning = el('broadcast-warning');
  const disconnectButton = el('disconnect-wallet');
  let artifact;
  let walletProvider;
  let validatedAccount = '';
  let simulation;
  let signUnsupported = false;
  let busy = true;
  let walletVersion = 0;

  function setStatus(message) {
    status.textContent = message;
  }

  function updateControls() {
    const connected = Boolean(walletProvider?.connected);
    const methods = approvedSessionMethods(walletProvider);
    const reviewed = Boolean(simulation && validatedAccount === WALLET);
    connectButton.disabled = busy || !artifact || connected;
    validateButton.disabled = busy || !connected;
    simulateButton.disabled = busy || !connected || !validatedAccount;
    signButton.hidden = !methods.includes(SIGN_METHOD) || signUnsupported;
    signButton.disabled = busy || !reviewed || !methods.includes(SIGN_METHOD) || signUnsupported;
    floatingSignButton.hidden = signButton.hidden || signButton.disabled;
    floatingSignButton.disabled = signButton.disabled;
    broadcastButton.hidden = !methods.includes(BROADCAST_METHOD) ||
      (methods.includes(SIGN_METHOD) && !signUnsupported);
    broadcastButton.disabled = busy || !reviewed || !methods.includes(BROADCAST_METHOD);
    broadcastWarning.hidden = broadcastButton.hidden;
    disconnectButton.disabled = busy || !connected;
  }

  async function run(action) {
    busy = true;
    updateControls();
    try {
      await action();
    } catch (error) {
      setStatus(`HOLD: ${error?.message || 'Wallet flow failed'}`);
    } finally {
      busy = false;
      updateControls();
    }
  }

  async function validateAndSimulate() {
    const provider = walletProvider;
    const version = walletVersion;
    validatedAccount = '';
    simulation = undefined;
    el('signed-result').hidden = true;
    setStatus('Validating wallet and simulating deployment…');
    const account = await validateWallet(provider);
    if (provider !== walletProvider || version !== walletVersion) {
      throw new Error('Wallet changed; validate and simulate again');
    }
    validatedAccount = account.toLowerCase();
    signUnsupported = !approvedSessionMethods(provider).includes(SIGN_METHOD);
    el('wallet-account').textContent = account;
    el('wallet-network').textContent = 'Ethereum Mainnet (chain ID 1)';
    el('wallet-methods').textContent = approvedSessionMethods(walletProvider).join(', ');
    el('simulation-block').textContent = 'Simulating…';
    updateControls();
    const result = await reviewDeployment(artifact, rpcRequest, (step, value) => {
      if (step === 'chainId') el('chain-id').textContent = `${value} (Ethereum Mainnet)`;
      if (step === 'call') el('call-result').textContent = `${(value.length - 2) / 2} bytes of runtime bytecode returned`;
      if (step === 'gas') el('gas-estimate').textContent = `${BigInt(value).toLocaleString()} gas`;
    });
    if (provider !== walletProvider || version !== walletVersion) {
      validatedAccount = '';
      throw new Error('Wallet changed during simulation; validate and simulate again');
    }
    simulation = result;
    el('simulation-block').textContent = simulation.blockNumber;
    el('estimated-cost').textContent = `${simulation.estimatedCostWei} wei`;
    el('sign-method-status').textContent = signUnsupported
      ? 'Not approved by this Ballet session; sign-only is unavailable.'
      : 'Approved by this Ballet session.';
    const methods = approvedSessionMethods(provider);
    setStatus(methods.includes(SIGN_METHOD) || methods.includes(BROADCAST_METHOD)
      ? 'Wallet validated and deployment simulated. Choose a wallet approval path.'
      : 'HOLD: This wallet session approved no supported transaction method. Reconnect Ballet.');
  }

  async function refreshBeforeApproval() {
    const provider = walletProvider;
    const version = walletVersion;
    let transaction;
    try {
      transaction = await prepareWalletApproval(provider, validatedAccount, simulation);
    } catch (error) {
      simulation = undefined;
      throw error;
    }
    if (provider !== walletProvider || version !== walletVersion) {
      simulation = undefined;
      throw new Error('Wallet changed; validate and simulate again');
    }
    if (!transaction) {
      await validateAndSimulate();
      throw new Error('Simulation refreshed. Review the updated details and approve again.');
    }
    return transaction;
  }

  function attachWallet(provider) {
    walletProvider = provider;
    provider.on('accountsChanged', () => {
      if (walletProvider !== provider) return;
      walletVersion++;
      validatedAccount = '';
      simulation = undefined;
      el('signed-result').hidden = true;
      updateControls();
      setStatus('Wallet account changed. Validate and simulate again.');
    });
    provider.on('chainChanged', () => {
      if (walletProvider !== provider) return;
      walletVersion++;
      validatedAccount = '';
      simulation = undefined;
      el('signed-result').hidden = true;
      updateControls();
      setStatus('Wallet network changed. Validate and simulate again.');
    });
    provider.on('disconnect', () => {
      if (walletProvider !== provider) return;
      walletVersion++;
      validatedAccount = '';
      simulation = undefined;
      walletProvider = undefined;
      updateControls();
      setStatus('Wallet disconnected.');
    });
    provider.on('display_uri', () => {
      if (walletProvider === provider) {
        setStatus('WalletConnect pairing is ready. Select Ballet in the wallet dialog.');
      }
    });
  }

  connectButton.addEventListener('click', () => run(async () => {
    setStatus('Opening Ballet wallet selection…');
    const provider = walletProvider || await createWalletProvider();
    attachWallet(provider);
    if (!provider.connected) {
      try {
        await withTimeout(provider.connect(), 25_000,
          `WalletConnect pairing failed. Add ${window.location.origin} to the Reown project allowed origins, then retry.`);
      } catch (error) {
        provider.modal?.close?.();
        await provider.disconnect().catch(() => {});
        if (walletProvider === provider) walletProvider = undefined;
        throw error;
      }
    }
    await validateAndSimulate();
  }));

  validateButton.addEventListener('click', () => run(validateAndSimulate));

  simulateButton.addEventListener('click', () => run(validateAndSimulate));
  disconnectButton.addEventListener('click', () => run(async () => {
    await walletProvider.disconnect();
  }));

  signButton.addEventListener('click', () => run(async () => {
    const transaction = await refreshBeforeApproval();
    let result;
    try {
      result = await requestSignOnly(walletProvider, transaction);
    } catch (error) {
      if (error?.code === -32601 || error?.code === 4200 ||
          /unsupported method|method not found/i.test(error?.message || '')) {
        signUnsupported = true;
        updateControls();
        throw new Error('Ballet does not support sign-only in this session. No fallback was attempted; use the separate broadcast option only if you intend to broadcast.');
      }
      throw error;
    }
    el('signed-hash').textContent = result.hash;
    el('signed-result').hidden = false;
    setStatus('Signed transaction verified against the reviewed deployment. It was NOT broadcast.');
  }));
  floatingSignButton.addEventListener('click', () => signButton.click());

  broadcastButton.addEventListener('click', () => run(async () => {
    if (!window.confirm(
      'eth_sendTransaction broadcasts the deployment to Ethereum Mainnet if you approve in Ballet. This is NOT sign-only. Continue to the wallet prompt?'
    )) {
      setStatus('Broadcast-capable wallet prompt cancelled.');
      return;
    }
    const transaction = await refreshBeforeApproval();
    const hash = await requestBroadcast(walletProvider, transaction);
    if (typeof hash !== 'string' || !/^0x[0-9a-f]{64}$/i.test(hash)) {
      throw new Error('Wallet returned an invalid broadcast transaction hash');
    }
    setStatus(`Ballet approved and broadcast the deployment: ${hash}`);
  }));

  connectButton.disabled = true;
  validateButton.disabled = true;
  simulateButton.disabled = true;
  signButton.disabled = true;
  broadcastButton.disabled = true;
  disconnectButton.disabled = true;
  updateControls();

  (async () => {
    try {
      const response = await fetch('./unsigned-review.json', {cache: 'no-store'});
      if (!response.ok) throw new Error(`Artifact unavailable (HTTP ${response.status})`);
      artifact = await verifyArtifact(await response.arrayBuffer());
      el('artifact-status').textContent = 'Pinned compiled payload and constructor addresses verified.';
      el('commit').textContent = artifact.commit;
      el('digest').textContent = ARTIFACT_SHA256;
    } catch (error) {
      el('artifact-status').textContent = `HOLD: ${error.message}`;
      setStatus(`HOLD: Artifact verification failed: ${error.message}`);
      busy = false;
      updateControls();
      return;
    }
    try {
      setStatus('Payload verified. Initializing WalletConnect…');
      const provider = await createWalletProvider();
      attachWallet(provider);
      if (provider.connected) {
        await validateAndSimulate();
      } else {
        setStatus('Payload verified. Connect Ballet to validate and simulate.');
      }
    } catch (error) {
      setStatus(`Wallet recovery or Mainnet simulation incomplete: ${error.message}`);
    } finally {
      busy = false;
      updateControls();
    }
  })();
}
