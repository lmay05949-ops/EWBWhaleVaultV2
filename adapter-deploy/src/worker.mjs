// Cloudflare Worker for the single EWBLienSettlementAdapter deployment.
//
// Ballet signs the CREATE in its own wallet; this Worker never holds a private
// key and never signs. It prepares the Foundry-built initcode at the live
// pending nonce, relays a signed raw transaction to Alchemy, and reads back the
// receipt and the deployed owner()/provider().
//
// Routes:
//   GET  /                  deploy console page
//   GET  /api/config        public constants and whether the RPC is configured
//   GET  /api/payload       CREATE payload at the live pending nonce
//   POST /api/broadcast     {"signedTransaction":"0x..."} -> eth_sendRawTransaction
//   GET  /api/receipt?hash= receipt, code size, owner() and provider() read-back
//
// Rules kept here:
//   - Alchemy first when ALCHEMY_API_KEY is set; otherwise public mainnet RPCs,
//     so the console works before any Worker secret is set; the key never leaves
//     the Worker and is redacted from errors
//   - the nonce is always read from the RPC (pending), never assumed
//   - failed or missing reads are null, never coerced to 0

import { keccak256, keccak256Hex } from './keccak.mjs';
import {
  CREATION_BYTECODE_BYTES,
  CREATION_BYTECODE_HEX,
  CREATION_BYTECODE_SHA256,
} from './adapter-bytecode.mjs';

const NO_STORE = 'no-store';
const JSON_CT = 'application/json; charset=utf-8';
const HTML_CT = 'text/html; charset=utf-8';
const CHAIN_ID = 1;
const CONTRACT = 'EWBLienSettlementAdapter';
const BALLET = '0xc82a59594560a3010f336ebe2e9cc4794dcd46cf';
const GAS_LIMIT = '0x1e8480'; // 2,000,000
const OWNER_SELECTOR = '0x8da5cb5b';
const PROVIDER_SELECTOR = '0x' + keccak256Hex(new TextEncoder().encode('provider()')).slice(2, 10);

function json(body, status = 200, extra = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': JSON_CT, 'cache-control': NO_STORE, 'x-content-type-options': 'nosniff', ...extra },
  });
}

function html(body) {
  return new Response(body, {
    status: 200,
    headers: { 'content-type': HTML_CT, 'cache-control': NO_STORE, 'x-content-type-options': 'nosniff' },
  });
}

function methodNotAllowed(allow) {
  return json({ ok: false, error: 'method not allowed', allow }, 405, { allow });
}

function retry(body, status = 503, seconds = 30) {
  return json(
    { ok: false, state: 'retry', retryable: true, retryAfterSeconds: seconds, ...body },
    status,
    { 'retry-after': String(seconds) },
  );
}

function redact(text, secret) {
  let out = String(text == null ? '' : text);
  if (secret) out = out.split(secret).join('[redacted]');
  return out.replace(/https?:\/\/[^\s"']+/g, '[alchemy endpoint redacted]');
}

function hexToBytes(hex) {
  const clean = String(hex).replace(/^0x/, '');
  const out = new Uint8Array(clean.length / 2);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(clean.slice(i * 2, i * 2 + 2), 16);
  return out;
}

function bytesToHex(bytes) {
  return Array.from(bytes).map((b) => b.toString(16).padStart(2, '0')).join('');
}

function addrWord(addr) {
  return String(addr).toLowerCase().replace(/^0x/, '').padStart(64, '0');
}

function rlpNonce(n) {
  if (n === 0) return Uint8Array.of(0x80);
  let h = n.toString(16);
  if (h.length % 2) h = '0' + h;
  const bytes = hexToBytes(h);
  if (bytes.length === 1 && bytes[0] < 0x80) return bytes;
  return Uint8Array.of(0x80 + bytes.length, ...bytes);
}

// CREATE address = last 20 bytes of keccak256(rlp([sender, nonce])).
function createAddress(senderHex, nonce) {
  const sender = hexToBytes(senderHex);
  const payload = Uint8Array.of(0x80 + sender.length, ...sender, ...rlpNonce(nonce));
  const list = Uint8Array.of(0xc0 + payload.length, ...payload);
  const hash = keccak256(list);
  return '0x' + bytesToHex(hash.slice(12));
}

const INITCODE = '0x' + CREATION_BYTECODE_HEX.replace(/^0x/, '').toLowerCase() + addrWord(BALLET);

const PUBLIC_RPC_ENDPOINTS = [
  'https://ethereum-rpc.publicnode.com',
  'https://eth.llamarpc.com',
  'https://cloudflare-eth.com',
];

function rpcEndpoints(env) {
  // Alchemy first when configured; otherwise public mainnet RPCs, so the
  // deploy console works before any Worker secret is set.
  const endpoints = [];
  for (const name of ['ALCHEMY_MAINNET_RPC_URL', 'MAINNET_RPC_URL']) {
    const value = String((env && env[name]) || '').trim();
    if (!value) continue;
    let host = '';
    try {
      host = new URL(value).hostname.toLowerCase();
    } catch (e) {
      host = '';
    }
    if (value.startsWith('https://') && (host === 'g.alchemy.com' || host.endsWith('.g.alchemy.com'))) {
      endpoints.push({ url: value, provider: 'alchemy', secret: '', source: name });
    }
  }
  const key = String((env && env.ALCHEMY_API_KEY) || '').trim();
  if (key) {
    endpoints.push({
      url: 'https://eth-mainnet.g.alchemy.com/v2/' + key,
      provider: 'alchemy',
      secret: key,
      source: 'ALCHEMY_API_KEY',
    });
  }
  if (endpoints.length > 0) return endpoints;
  return PUBLIC_RPC_ENDPOINTS.map((url) => ({ url, provider: 'public', secret: '', source: 'public' }));
}

async function rpcOnce(endpoint, method, params, timeoutMs = 15000) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetch(endpoint.url, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ jsonrpc: '2.0', id: 1, method, params: params || [] }),
      signal: controller.signal,
    });
    if (!res.ok) throw new Error('RPC answered HTTP ' + res.status);
    const payload = await res.json();
    if (payload.error) throw new Error(payload.error.message || 'RPC error');
    return payload.result;
  } catch (e) {
    if (e && e.name === 'AbortError') throw new Error(method + ' timed out');
    throw e;
  } finally {
    clearTimeout(timer);
  }
}

async function rpc(endpoints, method, params) {
  let lastError = null;
  for (const ep of endpoints) {
    try {
      return await rpcOnce(ep, method, params);
    } catch (e) {
      lastError = new Error(redact(e && e.message ? e.message : e, ep.secret));
    }
  }
  throw lastError || new Error('no RPC endpoint available');
}

function addressFromWord(word) {
  if (typeof word !== 'string' || !/^0x[0-9a-fA-F]{64}$/.test(word)) return null;
  return '0x' + word.slice(-40).toLowerCase();
}

async function buildPayload(endpoints) {
  const [nonceHex, gasPriceHex] = await Promise.all([
    rpc(endpoints, 'eth_getTransactionCount', [BALLET, 'pending']),
    rpc(endpoints, 'eth_gasPrice', []).catch(() => null),
  ]);
  const nonce = Number(BigInt(nonceHex));
  return {
    ok: true,
    chainId: CHAIN_ID,
    contract: CONTRACT,
    sender: BALLET,
    to: null,
    nonce,
    nonceSource: 'eth_getTransactionCount(pending)',
    value: '0x0',
    gasLimit: GAS_LIMIT,
    gasPriceWei: gasPriceHex || null,
    data: INITCODE,
    creationBytecodeBytes: CREATION_BYTECODE_BYTES,
    creationBytecodeSha256: CREATION_BYTECODE_SHA256,
    constructorArgsAbiEncoded: '0x' + addrWord(BALLET),
    predictedAddress: createAddress(BALLET, nonce),
    note: 'Sign this CREATE in Ballet (chain 1, value 0) and paste the signed raw transaction here to broadcast.',
  };
}

async function handlePayload(env) {
  const endpoints = rpcEndpoints(env);
  try {
    return json(await buildPayload(endpoints));
  } catch (e) {
    return json({ ok: false, error: redact(e && e.message ? e.message : e, endpoints[0].secret) }, 502);
  }
}

async function handleBroadcast(request, env) {
  const endpoints = rpcEndpoints(env);
  let body;
  try {
    body = await request.json();
  } catch (e) {
    return json({ ok: false, error: 'body must be JSON: {"signedTransaction":"0x..."}' }, 400);
  }
  const raw = body && body.signedTransaction;
  if (typeof raw !== 'string' || !/^0x([0-9a-fA-F]{2})+$/.test(raw) || raw.length < 130) {
    return json({ ok: false, error: 'signedTransaction must be a 0x-prefixed signed raw transaction' }, 400);
  }
  try {
    const hash = await rpc(endpoints, 'eth_sendRawTransaction', [raw]);
    return json({
      ok: true,
      transactionHash: hash,
      etherscan: 'https://etherscan.io/tx/' + hash,
      note: 'Broadcast to mainnet. Poll /api/receipt?hash=' + hash + ' for the deployed address.',
    });
  } catch (e) {
    const message = redact(e && e.message ? e.message : e, endpoints[0].secret);
    if (/already known|known transaction/i.test(message)) {
      const hash = keccak256Hex(hexToBytes(raw));
      return json({
        ok: true,
        transactionHash: hash,
        alreadyKnown: true,
        etherscan: 'https://etherscan.io/tx/' + hash,
        note: 'This signed transaction was already broadcast. Poll /api/receipt?hash=' + hash,
      });
    }
    return json({ ok: false, error: message }, 502);
  }
}

async function handleReceipt(url, env) {
  const endpoints = rpcEndpoints(env);
  const hash = url.searchParams.get('hash') || '';
  if (!/^0x[0-9a-fA-F]{64}$/.test(hash)) {
    return json({ ok: false, error: 'hash must be a 0x-prefixed 32-byte transaction hash' }, 400);
  }
  try {
    const receipt = await rpc(endpoints, 'eth_getTransactionReceipt', [hash]);
    if (!receipt) return json({ ok: true, pending: true, hash });
    const out = {
      ok: true,
      pending: false,
      hash,
      status: receipt.status === '0x1' ? 'success' : 'reverted',
      blockNumber: receipt.blockNumber ? Number(BigInt(receipt.blockNumber)) : null,
      contractAddress: receipt.contractAddress || null,
      gasUsed: receipt.gasUsed || null,
      from: receipt.from || null,
    };
    if (out.contractAddress) {
      const addr = out.contractAddress.toLowerCase();
      const [code, ownerWord, providerWord] = await Promise.all([
        rpc(endpoints, 'eth_getCode', [addr, 'latest']).catch(() => null),
        rpc(endpoints, 'eth_call', [{ to: addr, data: OWNER_SELECTOR }, 'latest']).catch(() => null),
        rpc(endpoints, 'eth_call', [{ to: addr, data: PROVIDER_SELECTOR }, 'latest']).catch(() => null),
      ]);
      const owner = addressFromWord(ownerWord);
      const provider = addressFromWord(providerWord);
      out.deployed = {
        address: addr,
        codeBytes: code && code.startsWith('0x') ? (code.length - 2) / 2 : null,
        owner,
        provider,
        ownerIsBallet: owner === BALLET,
        providerIsBallet: provider === BALLET,
        etherscan: {
          code: 'https://etherscan.io/address/' + addr + '#code',
          read: 'https://etherscan.io/address/' + addr + '#readContract',
          write: 'https://etherscan.io/address/' + addr + '#writeContract',
        },
      };
    }
    return json(out);
  } catch (e) {
    return json({ ok: false, error: redact(e && e.message ? e.message : e, endpoints[0].secret) }, 502);
  }
}

const CONSOLE_HTML = `<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>EWB adapter deploy</title>
<style>
body{font:15px/1.45 -apple-system,system-ui,sans-serif;margin:0;padding:16px;background:#111;color:#eee}
h1{font-size:18px;margin:0 0 4px}
p{color:#bbb;margin:6px 0}
label{display:block;margin:14px 0 4px;color:#bbb;font-size:13px}
button{font:inherit;padding:10px 16px;border-radius:8px;border:0;background:#e6c15a;color:#111;font-weight:600}
button:disabled{opacity:.5}
textarea{width:100%;box-sizing:border-box;background:#1b1b1b;color:#eee;border:1px solid #333;border-radius:8px;padding:8px;font:12px/1.4 ui-monospace,Menlo,monospace}
pre{white-space:pre-wrap;word-break:break-all;background:#1b1b1b;border:1px solid #333;border-radius:8px;padding:8px;font:12px/1.4 ui-monospace,Menlo,monospace}
a{color:#e6c15a}
</style></head><body>
<h1>EWBLienSettlementAdapter deploy</h1>
<p>Ballet signs the CREATE. This page prepares the payload and relays the signed transaction through Alchemy; no private key is held here.</p>
<label>CREATE payload (live nonce)</label>
<pre id="payload">loading...</pre>
<label>Signed raw transaction from Ballet</label>
<textarea id="signed" rows="5" placeholder="0x..."></textarea>
<p><button id="send">Broadcast</button></p>
<label>Result</label>
<pre id="result">-</pre>
<script>
var out = document.getElementById('result');
function show(id, value){ document.getElementById(id).textContent = value; }
fetch('/api/payload').then(function(r){ return r.json(); }).then(function(p){
  if (!p.ok) { show('payload', JSON.stringify(p, null, 2)); return; }
  var lines = [
    'chainId: ' + p.chainId,
    'from: ' + p.sender,
    'to: (contract creation)',
    'nonce: ' + p.nonce,
    'value: ' + p.value,
    'gasLimit: ' + p.gasLimit + ' (' + Number(BigInt(p.gasLimit)) + ')',
    'predictedAddress: ' + p.predictedAddress,
    'creationBytecodeBytes: ' + p.creationBytecodeBytes,
    '',
    'data:',
    p.data
  ];
  show('payload', lines.join('\\n'));
}).catch(function(e){ show('payload', 'unavailable: ' + e); });
document.getElementById('send').onclick = function(){
  var raw = document.getElementById('signed').value.trim();
  out.textContent = 'broadcasting...';
  fetch('/api/broadcast', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ signedTransaction: raw }) })
    .then(function(r){ return r.json(); })
    .then(function(b){
      if (!b.ok) { out.textContent = JSON.stringify(b, null, 2); return; }
      out.textContent = 'broadcast: ' + b.transactionHash + '\\n' + b.etherscan + '\\nchecking receipt...';
      var tries = 0;
      var timer = setInterval(function(){
        tries += 1;
        fetch('/api/receipt?hash=' + b.transactionHash).then(function(r){ return r.json(); }).then(function(rc){
          if (rc.pending && tries < 30) return;
          clearInterval(timer);
          out.textContent = JSON.stringify(rc, null, 2);
        });
      }, 4000);
    })
    .catch(function(e){ out.textContent = 'broadcast failed: ' + e; });
};
</script></body></html>`;

async function handle(request, env) {
  const url = new URL(request.url);
  const path = url.pathname.replace(/\/+$/, '') || '/';
  if (path === '/') {
    if (request.method !== 'GET') return methodNotAllowed('GET');
    return html(CONSOLE_HTML);
  }
  if (path === '/api/config') {
    if (request.method !== 'GET') return methodNotAllowed('GET');
    return json({
      ok: true,
      chainId: CHAIN_ID,
      contract: CONTRACT,
      sender: BALLET,
      gasLimit: GAS_LIMIT,
      creationBytecodeBytes: CREATION_BYTECODE_BYTES,
      creationBytecodeSha256: CREATION_BYTECODE_SHA256,
      constructorArgsAbiEncoded: '0x' + addrWord(BALLET),
      rpc: {
        configured: true,
        alchemyConfigured: rpcEndpoints(env)[0].provider === 'alchemy',
        publicFallback: rpcEndpoints(env)[0].provider !== 'alchemy',
      },
      signer: 'Ballet (the Worker holds no private key)',
    });
  }
  if (path === '/api/payload') {
    if (request.method !== 'GET') return methodNotAllowed('GET');
    return handlePayload(env);
  }
  if (path === '/api/broadcast') {
    if (request.method !== 'POST') return methodNotAllowed('POST');
    return handleBroadcast(request, env);
  }
  if (path === '/api/receipt') {
    if (request.method !== 'GET') return methodNotAllowed('GET');
    return handleReceipt(url, env);
  }
  return json({ ok: false, error: 'not found', path }, 404);
}

export default {
  async fetch(request, env) {
    try {
      return await handle(request, env);
    } catch (e) {
      return json({ ok: false, error: e && e.message ? e.message : String(e) }, 500);
    }
  },
};
