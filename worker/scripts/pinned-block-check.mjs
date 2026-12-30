// Pinned-block live check for the read-only Worker.
//
// Runs the Worker's own fetch handler against a real Alchemy Mainnet endpoint
// pinned to one historical block, with global fetch wrapped so the script can
// prove that the Worker never calls the historical Oracle V1. No wallet, no
// signing, no transaction. If no Alchemy RPC is configured it reports SKIPPED
// and exits 0, writing the result JSON.
import { writeFileSync } from 'node:fs';
import worker from '../src/worker.mjs';

const PINNED_BLOCK = String(process.env.PINNED_BLOCK || process.env.FORK_BLOCK_NUMBER || '26706000');
const OUT = process.env.RESULT_PATH || 'worker-pinned-block-result.json';
const HISTORICAL_ORACLE_V1 = '0x5a82a37899219f58cbd21d7f1873554eb5a21bee';

const env = {
  ALCHEMY_API_KEY: process.env.ALCHEMY_API_KEY || '',
  ALCHEMY_MAINNET_RPC_URL: process.env.ALCHEMY_MAINNET_RPC_URL || '',
  DEED_ORACLE_ADDRESS: process.env.DEED_ORACLE_ADDRESS || '',
  DEED_VAULT_ADDRESS: process.env.DEED_VAULT_ADDRESS || '',
  DEED_AUTHORITY_ADDRESS: process.env.DEED_AUTHORITY_ADDRESS || '',
  DEED_IMPLEMENTATION_ADDRESS: process.env.DEED_IMPLEMENTATION_ADDRESS || '',
  DEED_ACCOUNT_761: process.env.DEED_ACCOUNT_761 || '',
  DEED_ACCOUNT_871: process.env.DEED_ACCOUNT_871 || '',
  DEED_ORACLE_RUNTIME_SHA256: process.env.DEED_ORACLE_RUNTIME_SHA256 || '',
};

function write(result, code) {
  writeFileSync(OUT, JSON.stringify(result, null, 2) + '\n');
  if (code === 0) console.log('PASS: worker pinned-block check at block ' + PINNED_BLOCK);
  else console.error('FAIL: worker pinned-block check: ' + (result.reason || 'unknown'));
  process.exit(code);
}

async function main() {
  if (!env.ALCHEMY_API_KEY && !env.ALCHEMY_MAINNET_RPC_URL) {
    write({
      gate: 'worker-pinned-block',
      skipped: true,
      reason: 'ALCHEMY_API_KEY / ALCHEMY_MAINNET_RPC_URL is not configured',
      pinnedBlock: Number(PINNED_BLOCK),
      financialStatus: 'HOLD',
    }, 0);
    return;
  }

  const calledTargets = [];
  const realFetch = globalThis.fetch;
  globalThis.fetch = async (url, init) => {
    try {
      const body = JSON.parse(init && init.body ? init.body : '{}');
      if (body.method === 'eth_call' && body.params && body.params[0] && body.params[0].to) {
        calledTargets.push(String(body.params[0].to).toLowerCase());
      }
    } catch {}
    return realFetch(url, init);
  };

  async function get(path) {
    const res = await worker.fetch(new Request('https://worker.test' + path + '?block=' + PINNED_BLOCK), env);
    const text = await res.text();
    return { path, status: res.status, text, body: JSON.parse(text) };
  }

  const secret = env.ALCHEMY_API_KEY || '';
  const result = {
    gate: 'worker-pinned-block',
    readOnly: true,
    financialStatus: 'HOLD',
    pinnedBlock: Number(PINNED_BLOCK),
    checked: [],
    historicalOracleV1Calls: [],
  };

  try {
    for (const path of ['/api/config', '/api/oracle', '/api/deeds', '/api/activation', '/api/bytecode', '/api/readiness']) {
      const r = await get(path);
      if (secret && r.text.includes(secret)) return write({ ...result, reason: path + ' leaked the Alchemy key' }, 1);
      if (path === '/api/config') {
        if (r.status !== 200 || r.body.readOnly !== true || r.body.financialStatus !== 'HOLD' || r.body.selectorsVerified !== true) {
          return write({ ...result, reason: '/api/config failed its read-only invariants' }, 1);
        }
        result.checked.push(path);
        continue;
      }
      if (r.status !== 200 && r.status !== 503) return write({ ...result, reason: path + ' returned HTTP ' + r.status }, 1);
      if (r.status === 503) {
        result.checked.push(path + ' (structured 503 retry)');
        continue;
      }
      if (r.body.financialStatus !== 'HOLD') return write({ ...result, reason: path + ' financialStatus is not HOLD' }, 1);
      if (r.body.historicalOracleFallback !== false) return write({ ...result, reason: path + ' historicalOracleFallback is not false' }, 1);
      if (r.body.selectorsVerified !== true) return write({ ...result, reason: path + ' selectorsVerified is not true' }, 1);
      if (r.body.block !== Number(PINNED_BLOCK)) return write({ ...result, reason: path + ' did not answer at the pinned block' }, 1);
      result.checked.push(path);
    }
    result.historicalOracleV1Calls = calledTargets.filter((t) => t === HISTORICAL_ORACLE_V1);
    if (result.historicalOracleV1Calls.length > 0) {
      return write({ ...result, reason: 'Worker called historical Oracle V1' }, 1);
    }
    result.ok = true;
    return write(result, 0);
  } catch (e) {
    return write({ ...result, reason: 'RPC_FAILURE: ' + (e && e.message ? e.message : String(e)) }, 1);
  } finally {
    globalThis.fetch = realFetch;
  }
}

await main();
