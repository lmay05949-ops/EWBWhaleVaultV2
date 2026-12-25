export const ARTIFACT_SHA256 = '6435afc798d47daa60c9d33f932055c2c5a3faa955705c51825f2c81375d61df';
export const RPC_URL = 'https://ethereum-rpc.publicnode.com';
const COMMIT = 'c51c8f0d92b2c4898fca4eb6c22a50a898deeff9';
const WALLET = '0xc82a59594560a3010f336ebe2e9cc4794dcd46cf';

export async function verifyArtifact(bytes, cryptoApi = globalThis.crypto) {
  const hash = await cryptoApi.subtle.digest('SHA-256', bytes);
  const digest = Array.from(new Uint8Array(hash), byte => byte.toString(16).padStart(2, '0')).join('');
  if (digest !== ARTIFACT_SHA256) throw new Error('Artifact SHA-256 mismatch');
  const p = JSON.parse(new TextDecoder().decode(bytes));
  const constructorArgs = WALLET.slice(2).padStart(64, '0').repeat(2);
  if (p.chainId !== 1 || p.fromAddress !== WALLET || p.to !== null ||
      p.value !== '0' || p.status !== 'HOLD_UNTESTED' || p.commit !== COMMIT ||
      typeof p.data !== 'string' || !/^0x(?:[0-9a-f]{2})+$/i.test(p.data) ||
      p.data.length <= 2 + constructorArgs.length ||
      !p.data.toLowerCase().endsWith(constructorArgs)) {
    throw new Error('Artifact identity mismatch');
  }
  return p;
}

export async function rpcRequest(method, params, fetchImpl = globalThis.fetch) {
  const response = await fetchImpl(RPC_URL, {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({jsonrpc: '2.0', id: 1, method, params}),
    signal: AbortSignal.timeout(20_000)
  });
  if (!response.ok) throw new Error(`Ethereum RPC HTTP ${response.status}`);
  const payload = await response.json();
  if (payload.jsonrpc !== '2.0' || payload.id !== 1) {
    throw new Error('Invalid Ethereum RPC response');
  }
  if (payload.error) {
    throw new Error(`Ethereum RPC ${method} failed: ${payload.error.message || 'unknown error'}`);
  }
  return payload.result;
}

export async function reviewDeployment(artifact, rpc = rpcRequest, onStep = () => {}) {
  const chainId = await rpc('eth_chainId', []);
  onStep('chainId', chainId);
  if (chainId !== '0x1') throw new Error(`Unsupported network (chain ${chainId})`);

  const transaction = {
    from: artifact.fromAddress,
    data: artifact.data,
    value: '0x0'
  };
  const returnedCode = await rpc('eth_call', [transaction, 'latest']);
  if (typeof returnedCode !== 'string' || !/^0x(?:[0-9a-f]{2})+$/i.test(returnedCode)) {
    throw new Error('Deployment simulation returned no runtime bytecode');
  }
  onStep('call', returnedCode);

  const gas = await rpc('eth_estimateGas', [transaction]);
  if (typeof gas !== 'string' || !/^0x[0-9a-f]+$/i.test(gas) || BigInt(gas) === 0n) {
    throw new Error('Ethereum RPC returned an invalid gas estimate');
  }
  onStep('gas', gas);
  return {chainId, returnedCode, gas};
}

if (typeof document !== 'undefined') {
  (async () => {
    const status = document.getElementById('artifact-status');
    try {
      const response = await fetch('./unsigned-review.json', {cache: 'no-store'});
      if (!response.ok) throw new Error(`Artifact unavailable (HTTP ${response.status})`);
      const artifact = await verifyArtifact(await response.arrayBuffer());
      status.textContent = 'Pinned artifact and constructor verified.';
      document.getElementById('commit').textContent = artifact.commit;
      document.getElementById('digest').textContent = ARTIFACT_SHA256;
      document.getElementById('rpc-status').textContent = 'Checking deployment with read-only Ethereum RPC…';
      try {
        await reviewDeployment(artifact, rpcRequest, (step, value) => {
          if (step === 'chainId') document.getElementById('chain-id').textContent = `${value} (Ethereum Mainnet)`;
          if (step === 'call') document.getElementById('call-result').textContent = `${(value.length - 2) / 2} bytes of runtime bytecode returned`;
          if (step === 'gas') document.getElementById('gas-estimate').textContent = `${BigInt(value).toLocaleString()} gas`;
        });
        document.getElementById('rpc-status').textContent = 'Read-only deployment simulation completed. No transaction was sent.';
      } catch (error) {
        document.getElementById('rpc-status').textContent = `Read-only RPC review incomplete: ${error.message}`;
      }
    } catch (error) {
      status.textContent = `HOLD: ${error.message}`;
      document.getElementById('rpc-status').textContent = 'Artifact verification failed; RPC review was not started.';
    }
  })();
}
