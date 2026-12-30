// Read-only Cloudflare Worker for the EWB deed readiness surface.
//
// Routes (GET only; unknown /api/* -> 404 JSON; non-GET -> 405 Allow: GET):
//   /api/config      public addresses, expected runtime hashes, selector check
//   /api/oracle      EWBFloorOracleFresh values (no historical Oracle V1 fallback)
//   /api/deeds       ERC-6551 deed accounts #761 and #871
//   /api/activation  independent contract-link, signature and activation checks
//   /api/bytecode    runtime SHA-256 checks against the deed manifest
//   /api/readiness   all of the above in one pinned-block snapshot
//
// Rules kept here:
//   - Alchemy only (no public RPC fallback); the RPC key/URL never leaves the Worker
//   - one pinned block per request (?block=<number> optional; default latest block)
//   - failed or missing reads are null with status "unavailable", never coerced to 0
//   - no wallet, no signing, no transaction, no write; FINANCIAL_STATUS = HOLD
//   - historical Oracle V1 is never read or used as a fallback
//   - selectorsVerified is derived from a known-answer run on every request

import { SELECTORS, verifySelectors } from './selectors.mjs';
import {
  EXPECTED_RUNTIME_BYTES,
  EXPECTED_RUNTIME_SHA256,
  verifyRuntime,
} from './verifier.mjs';

const NO_STORE = 'no-store';
const JSON_CT = 'application/json; charset=utf-8';
const CHAIN_ID = 1;
const BALLET = '0xc82a59594560a3010f336ebe2e9cc4794dcd46cf';
const REGISTRY = '0x000000006551c19487814612e58fe06813775758';
const NFT = '0x0c06d6a17eb208a9bc7bd698eb6f22379209e3a4';
const DEED_ID = '0x0f33fe0857a45ce51343d69f5d8e7f91cf598bf3218722ff56fd2f2937eb24af';
const FACE_PER_RIGHT = '315000000000000000000';
const SUPER_RARE_FLOOR = '22000000000000000000';
// Reference only: the Worker never calls this historical oracle.
const HISTORICAL_ORACLE_V1 = '0x5a82a37899219f58cbd21d7f1873554eb5a21bee';

function json(body, status = 200, extra = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': JSON_CT, 'cache-control': NO_STORE, 'x-content-type-options': 'nosniff', ...extra },
  });
}

function retry(body, status = 503, seconds = 30) {
  return json(
    { ok: false, state: 'retry', retryable: true, retryAfterSeconds: seconds, financialStatus: 'HOLD', ...body },
    status,
    { 'retry-after': String(seconds) },
  );
}

function redact(text, secret) {
  let out = String(text == null ? '' : text);
  if (secret) out = out.split(secret).join('[redacted]');
  return out.replace(/https?:\/\/[^\s"']+/g, '[alchemy endpoint redacted]');
}

function padWord(value) {
  if (typeof value === 'number' || typeof value === 'bigint') return BigInt(value).toString(16).padStart(64, '0');
  const hex = String(value).toLowerCase().replace(/^0x/, '');
  return hex.padStart(64, '0');
}

function wordHex(n) {
  return BigInt(n).toString(16).padStart(64, '0');
}

function addressArg(addr) {
  return String(addr).toLowerCase().replace(/^0x/, '').padStart(64, '0');
}

function isAddress(value) {
  return typeof value === 'string' && /^0x[0-9a-fA-F]{40}$/.test(value) && BigInt(value) !== 0n;
}

function normalizedAddress(value) {
  return isAddress(value) ? value.toLowerCase() : null;
}

function units(weiString, decimals) {
  if (weiString == null) return null;
  const s = BigInt(weiString).toString().padStart(decimals + 1, '0');
  const whole = s.slice(0, -decimals);
  const frac = s.slice(-decimals).replace(/0+$/, '');
  return whole + (frac ? '.' + frac : '');
}

function rpcEndpoint(env) {
  // Alchemy only: no public RPC endpoint fallback.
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
      return { url: value, provider: 'alchemy', secret: '', source: name };
    }
  }
  const key = String((env && env.ALCHEMY_API_KEY) || '').trim();
  if (key) return { url: 'https://eth-mainnet.g.alchemy.com/v2/' + key, provider: 'alchemy', secret: key, source: 'ALCHEMY_API_KEY' };
  return null;
}

async function rpc(endpoint, method, params, timeoutMs = 15000) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetch(endpoint.url, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ jsonrpc: '2.0', id: 1, method, params: params || [] }),
      signal: controller.signal,
    });
    if (!res.ok) throw new Error('Alchemy answered HTTP ' + res.status);
    const payload = await res.json();
    if (payload.error) throw new Error(payload.error.message || 'Alchemy RPC error');
    return payload.result;
  } catch (e) {
    if (e && e.name === 'AbortError') throw new Error(method + ' timed out');
    throw e;
  } finally {
    clearTimeout(timer);
  }
}

function readConfig(env) {
  return {
    chainId: CHAIN_ID,
    financialStatus: 'HOLD',
    readOnly: true,
    registry: REGISTRY,
    nft: NFT,
    deedId: DEED_ID,
    controller: BALLET,
    beneficiary: BALLET,
    facePerRightWei: FACE_PER_RIGHT,
    combinedFaceWei: '630000000000000000000',
    oracle: {
      address: normalizedAddress(env && env.DEED_ORACLE_ADDRESS),
      contract: 'EWBFloorOracleFresh',
      historicalOracleFallback: false,
      historicalOracleV1ReferenceOnly: HISTORICAL_ORACLE_V1,
      expectedTier0FloorWei: FACE_PER_RIGHT,
      expectedTier1FloorWei: SUPER_RARE_FLOOR,
    },
    vault: normalizedAddress(env && env.DEED_VAULT_ADDRESS),
    authority: normalizedAddress(env && env.DEED_AUTHORITY_ADDRESS),
    implementation: normalizedAddress(env && env.DEED_IMPLEMENTATION_ADDRESS),
    account761: normalizedAddress(env && env.DEED_ACCOUNT_761),
    account871: normalizedAddress(env && env.DEED_ACCOUNT_871),
    expectedRuntimeSha256: {
      EWBUnmintedDeedAccount: EXPECTED_RUNTIME_SHA256.EWBUnmintedDeedAccount,
      EWBMintingRightsAuthority: EXPECTED_RUNTIME_SHA256.EWBMintingRightsAuthority,
      EWBUnmintedRightsVault: EXPECTED_RUNTIME_SHA256.EWBUnmintedRightsVault,
      EWBFloorOracleFresh: normalizedSha(env && env.DEED_ORACLE_RUNTIME_SHA256),
    },
  };
}

function normalizedSha(value) {
  if (typeof value !== 'string') return null;
  const clean = value.trim().replace(/^0x/, '').toLowerCase();
  return /^[0-9a-f]{64}$/.test(clean) ? clean : null;
}

async function ethCall(rpcFn, to, data, blockTag) {
  try {
    const raw = await rpcFn('eth_call', [{ to, data }, blockTag]);
    if (typeof raw !== 'string' || !raw.startsWith('0x')) return { ok: false, raw: null, error: 'empty response' };
    return { ok: true, raw };
  } catch (e) {
    return { ok: false, raw: null, error: e && e.message ? e.message : String(e) };
  }
}

function readWordRaw(raw, wordIndex = 0) {
  if (!raw || raw.length < 2 + 64 * (wordIndex + 1)) return null;
  return raw.slice(2 + 64 * wordIndex, 2 + 64 * (wordIndex + 1));
}

function valueResult(callResult, decoder, label) {
  if (!callResult.ok) return { status: 'unavailable', value: null, error: callResult.error, source: label };
  try {
    const decoded = decoder(callResult.raw);
    if (decoded === null || decoded === undefined) return { status: 'unavailable', value: null, error: 'unexpected return data', source: label };
    return { status: 'read', value: decoded, source: label };
  } catch (e) {
    return { status: 'unavailable', value: null, error: e && e.message ? e.message : String(e), source: label };
  }
}

const decUint = (raw) => {
  const w = readWordRaw(raw, 0);
  return w === null ? null : BigInt('0x' + w).toString();
};
const decAddress = (raw) => {
  const w = readWordRaw(raw, 0);
  return w === null ? null : '0x' + w.slice(24).toLowerCase();
};
const decBytes32 = (raw) => {
  const w = readWordRaw(raw, 0);
  return w === null ? null : '0x' + w.toLowerCase();
};
const decBool = (raw) => {
  const v = decUint(raw);
  if (v === null) return null;
  return v === '0' ? false : v === '1' ? true : null;
};
const decToken = (raw) => {
  if (!raw || raw.length < 2 + 64 * 3) return null;
  const chainId = BigInt('0x' + readWordRaw(raw, 0)).toString();
  const tokenContract = '0x' + readWordRaw(raw, 1).slice(24).toLowerCase();
  const tokenId = BigInt('0x' + readWordRaw(raw, 2)).toString();
  return { chainId, tokenContract, tokenId };
};

async function callField(rpcFn, to, selector, args, blockTag, decoder, label) {
  const extra = args ? String(args).replace(/^0x/, '') : '';
  const data = selector + extra;
  const result = await ethCall(rpcFn, to, data, blockTag);
  return valueResult(result, decoder, label);
}

async function readOracle(rpcFn, cfg, blockTag) {
  const base = {
    contract: 'EWBFloorOracleFresh',
    address: cfg.oracle.address,
    historicalOracleFallback: false,
    historicalOracleV1ReferenceOnly: HISTORICAL_ORACLE_V1,
    values: {},
  };
  if (!cfg.oracle.address) {
    return {
      ...base,
      status: 'unavailable',
      reason: 'DEED_ORACLE_ADDRESS is not configured; historical Oracle V1 fallback is prohibited',
    };
  }
  const code = await rpcFn('eth_getCode', [cfg.oracle.address, blockTag]);
  if (!code || code === '0x') return { ...base, status: 'not-deployed', codeBytes: 0 };
  const addr = cfg.oracle.address;
  const q = (name, selectorKey, args, decoder) => callField(rpcFn, addr, SELECTORS[selectorKey], args, blockTag, decoder, 'oracle.' + name);
  const values = {
    owner: await q('OWNER', 'OWNER', '', decAddress),
    tierCount: await q('TIER_COUNT', 'TIER_COUNT', '', decUint),
    tier0FloorWei: await q('getTierFloorETH(0)', 'getTierFloorETH', wordHex(0), decUint),
    tier1FloorWei: await q('getTierFloorETH(1)', 'getTierFloorETH', wordHex(1), decUint),
    floorPriceEthWei: await q('getFloorPriceETH', 'getFloorPriceETH', '', decUint),
    ethUsdWei: await q('getETHUSDPrice', 'getETHUSDPrice', '', decUint),
    manualFloorMaxAge: await q('manualFloorMaxAge', 'manualFloorMaxAge', '', decUint),
    maxManualFloorNoTwap: await q('maxManualFloorNoTwap', 'maxManualFloorNoTwap', '', decUint),
    chainlinkMaxAge: await q('chainlinkMaxAge', 'chainlinkMaxAge', '', decUint),
    twapSource: await q('twapSource', 'twapSource', '', decAddress),
  };
  if (values.ethUsdWei.status === 'read') values.ethUsd = { status: 'read', value: units(values.ethUsdWei.value, 18), source: 'derived from oracle.getETHUSDPrice()' };
  if (values.floorPriceEthWei.status === 'read') values.floorPriceEth = { status: 'read', value: units(values.floorPriceEthWei.value, 18), source: 'derived from oracle.getFloorPriceETH()' };
  if (values.tier0FloorWei.status === 'read') values.tier0FloorEth = { status: 'read', value: units(values.tier0FloorWei.value, 18), source: 'derived from oracle.getTierFloorETH(0)' };
  if (values.tier1FloorWei.status === 'read') values.tier1FloorEth = { status: 'read', value: units(values.tier1FloorWei.value, 18), source: 'derived from oracle.getTierFloorETH(1)' };
  const anyRead = Object.values(values).some((v) => v.status === 'read');
  return { ...base, status: anyRead ? 'read' : 'unavailable', codeBytes: (code.length - 2) / 2, values };
}

async function deriveAccount(rpcFn, cfg, tokenId, blockTag) {
  if (!cfg.implementation) return { status: 'unavailable', address: cfg['account' + tokenId] || null, reason: 'DEED_IMPLEMENTATION_ADDRESS not configured' };
  const data = SELECTORS.account
    + addressArg(cfg.implementation)
    + wordHex(0)
    + wordHex(1)
    + addressArg(NFT)
    + wordHex(tokenId);
  const res = await ethCall(rpcFn, REGISTRY, data, blockTag);
  if (!res.ok) return { status: 'unavailable', address: cfg['account' + tokenId] || null, error: res.error };
  let derived = null;
  try {
    derived = decAddress(res.raw);
  } catch (e) {
    derived = null;
  }
  const configured = cfg['account' + tokenId] || null;
  return { status: 'read', address: derived, configuredAddress: configured, matchesConfigured: configured ? derived === configured : null };
}

async function readDeed(rpcFn, cfg, tokenId, blockTag) {
  const base = { tokenId: String(tokenId), controller: BALLET, historicalFallback: false };
  if (!cfg.implementation) return { ...base, status: 'unavailable', reason: 'DEED_IMPLEMENTATION_ADDRESS not configured' };
  const implCode = await rpcFn('eth_getCode', [cfg.implementation, blockTag]);
  const implDeployed = Boolean(implCode && implCode !== '0x');
  const derived = await deriveAccount(rpcFn, cfg, tokenId, blockTag);
  if (derived.status !== 'read') return { ...base, status: 'unavailable', reason: derived.error || derived.reason, implementationDeployed: implDeployed };
  if (!implDeployed) return { ...base, status: 'implementation-not-deployed', account: derived.address, implementationDeployed: false };
  const account = derived.address;
  const code = await rpcFn('eth_getCode', [account, blockTag]);
  if (!code || code === '0x') {
    return { ...base, status: 'not-deployed', account, implementationDeployed: true, codeBytes: 0, tokenBinding: null };
  }
  const q = (name, selectorKey, args, decoder) => callField(rpcFn, account, SELECTORS[selectorKey], args, blockTag, decoder, 'account.' + tokenId + '.' + name);
  const token = await q('token', 'token', '', decToken);
  let binding = null;
  if (token.status === 'read') {
    binding = {
      status: token.value.chainId === '1' && token.value.tokenContract === NFT && token.value.tokenId === String(tokenId) ? 'pass' : 'fail',
      chainId: token.value.chainId,
      tokenContract: token.value.tokenContract,
      tokenId: token.value.tokenId,
      expected: { chainId: '1', tokenContract: NFT, tokenId: String(tokenId) },
    };
  } else {
    binding = { status: 'unavailable', error: token.error };
  }
  return {
    ...base,
    status: binding.status === 'pass' ? 'bound' : binding.status === 'fail' ? 'mismatch' : 'unavailable',
    account,
    codeBytes: (code.length - 2) / 2,
    implementationDeployed: true,
    configuredAccountMatches: derived.matchesConfigured,
    tokenBinding: binding,
    deedAuthority: await q('deedAuthority', 'deedAuthority', '', decAddress),
    deedSigner: await q('deedSigner', 'deedSigner', '', decAddress),
    deedSignerRevoked: await q('deedSignerRevoked', 'deedSignerRevoked', '', decBool),
  };
}

async function readDeeds(rpcFn, cfg, blockTag) {
  return {
    implementation: cfg.implementation,
    registry: REGISTRY,
    collection: NFT,
    accounts: {
      '761': await readDeed(rpcFn, cfg, 761, blockTag),
      '871': await readDeed(rpcFn, cfg, 871, blockTag),
    },
  };
}

async function readActivation(rpcFn, cfg, blockTag) {
  const checks = [];
  const add = (name, status, value, detail) => checks.push({ name, status, value: value === undefined ? null : value, detail: detail || null });
  const failClosed = (name, reason) => add(name, 'unavailable', null, reason);

  if (!cfg.authority || !cfg.vault) {
    failClosed('configuration', 'DEED_AUTHORITY_ADDRESS and DEED_VAULT_ADDRESS must both be configured');
    return { activationVerified: false, checks, historicalOracleFallback: false };
  }
  const now = await blockTimestamp(rpcFn, blockTag);
  const codeAuth = await rpcFn('eth_getCode', [cfg.authority, blockTag]);
  const codeVault = await rpcFn('eth_getCode', [cfg.vault, blockTag]);
  add('authority code', codeAuth && codeAuth !== '0x' ? 'pass' : 'fail', codeAuth ? (codeAuth.length - 2) / 2 : 0);
  add('vault code', codeVault && codeVault !== '0x' ? 'pass' : 'fail', codeVault ? (codeVault.length - 2) / 2 : 0);
  if (!codeAuth || codeAuth === '0x' || !codeVault || codeVault === '0x') {
    return { activationVerified: false, checks, historicalOracleFallback: false };
  }

  const qa = (name, selectorKey, args, decoder) => callField(rpcFn, cfg.authority, SELECTORS[selectorKey], args, blockTag, decoder, 'authority.' + name);
  const qv = (name, selectorKey, args, decoder) => callField(rpcFn, cfg.vault, SELECTORS[selectorKey], args, blockTag, decoder, 'vault.' + name);
  const checkEq = async (name, callPromise, expected) => {
    const r = await callPromise;
    if (r.status !== 'read') return add(name, 'unavailable', null, r.error || 'read failed');
    const ok = String(r.value).toLowerCase() === String(expected).toLowerCase();
    add(name, ok ? 'pass' : 'fail', r.value, ok ? null : 'expected ' + expected);
  };

  await checkEq('authority.owner is Ballet', qa('owner', 'owner', '', decAddress), BALLET);
  await checkEq('authority.controller is Ballet', qa('controller', 'controller', '', decAddress), BALLET);
  await checkEq('authority.vault is configured vault', qa('vault', 'vault', '', decAddress), cfg.vault);
  await checkEq('authority.implementation is configured implementation', qa('implementation', 'implementation', '', decAddress), cfg.implementation);
  await checkEq('vault.owner is Ballet', qv('owner', 'owner', '', decAddress), BALLET);
  await checkEq('vault.controller is Ballet', qv('controller', 'controller', '', decAddress), BALLET);
  await checkEq('vault.deedAuthority is configured authority', qv('deedAuthority', 'deedAuthority', '', decAddress), cfg.authority);
  await checkEq('vault.oracle is configured fresh oracle', qv('oracle', 'oracle', '', decAddress), cfg.oracle.address);

  const deedHash = await qa('deedHash', 'deedHash', '', decBytes32);
  if (deedHash.status === 'read' && deedHash.value !== '0x' + '00'.repeat(32)) {
    add('authority.deedHash is bound', 'pass', deedHash.value);
  } else {
    add('authority.deedHash is bound', deedHash.status === 'read' ? 'fail' : 'unavailable', deedHash.value, deedHash.error || 'deedHash is zero');
  }
  const whaleLockId = await qa('whaleLockId', 'whaleLockId', '', decUint);
  add('authority.whaleLockId set', whaleLockId.status === 'read' && whaleLockId.value !== '0' ? 'pass' : whaleLockId.status === 'read' ? 'fail' : 'unavailable', whaleLockId.value, whaleLockId.error);
  const locked = await qa('locked', 'locked', '', decBool);
  add('authority.locked', locked.status === 'read' ? (locked.value === true ? 'pass' : 'fail') : 'unavailable', locked.value, locked.error);
  const enforced = now === null ? { status: 'unavailable', value: null, error: 'block timestamp unavailable' } : await qa('enforced(now)', 'enforced', wordHex(now), decBool);
  add('authority.enforced(now)', enforced.status === 'read' ? (enforced.value === true ? 'pass' : 'fail') : 'unavailable', enforced.value, enforced.error);

  const oracleFloor = await qa('oracleFloorEth', 'oracleFloorEth', '', decUint);
  if (oracleFloor.status === 'read' && cfg.oracle && cfg.oracle.address) {
    const tier0 = await callField(rpcFn, cfg.oracle.address, SELECTORS.getTierFloorETH, wordHex(0), blockTag, decUint, 'oracle.getTierFloorETH(0)');
    if (tier0.status === 'read') {
      const ok = oracleFloor.value === tier0.value && oracleFloor.value === FACE_PER_RIGHT;
      add('authority.oracleFloorEth matches fresh oracle tier 0 (315 ETH)', ok ? 'pass' : 'fail', oracleFloor.value, ok ? null : 'oracle tier0=' + tier0.value);
    } else {
      add('authority.oracleFloorEth matches fresh oracle tier 0 (315 ETH)', 'unavailable', oracleFloor.value, tier0.error || 'oracle read failed');
    }
  } else {
    add('authority.oracleFloorEth matches fresh oracle tier 0 (315 ETH)', 'unavailable', oracleFloor.value, oracleFloor.error || 'fresh oracle not configured; historical oracle fallback prohibited');
  }

  for (const tokenId of [761, 871]) {
    const derived = await deriveAccount(rpcFn, cfg, tokenId, blockTag);
    const bound = await qa('boundAccount(' + tokenId + ')', 'boundAccount', wordHex(tokenId), decAddress);
    if (bound.status === 'read' && derived.status === 'read') {
      add('authority.boundAccount(' + tokenId + ') matches registry account', bound.value === derived.address ? 'pass' : 'fail', bound.value, bound.value === derived.address ? null : 'registry derived ' + derived.address);
    } else {
      add('authority.boundAccount(' + tokenId + ') matches registry account', 'unavailable', bound.value, bound.error || derived.error || derived.reason);
    }
    if (deedHash.status === 'read') {
      const approved = await qa('boundAccountApproved(deedHash,' + tokenId + ')', 'boundAccountApproved', '0x' + deedHash.value.replace(/^0x/, '') + wordHex(tokenId), decBool);
      add('independent signature approval for ' + tokenId, approved.status === 'read' ? (approved.value === true ? 'pass' : 'fail') : 'unavailable', approved.value, approved.error);
    } else {
      add('independent signature approval for ' + tokenId, 'unavailable', null, 'deedHash unavailable');
    }
    if (whaleLockId.status === 'read') {
      await checkEq('vault.tokenIdToLockId(' + tokenId + ') is whaleLockId', qv('tokenIdToLockId(' + tokenId + ')', 'tokenIdToLockId', wordHex(tokenId), decUint), whaleLockId.value);
      await checkEq('vault.isMintingRightLocked(' + tokenId + ')', qv('isMintingRightLocked(' + tokenId + ')', 'isMintingRightLocked', wordHex(tokenId), decBool), 'true');
    } else {
      add('vault lock link for ' + tokenId, 'unavailable', null, 'whaleLockId unavailable');
    }
    if (derived.status === 'read') {
      const accCode = await rpcFn('eth_getCode', [derived.address, blockTag]);
      add('account ' + tokenId + ' code', accCode && accCode !== '0x' ? 'pass' : 'fail', accCode ? (accCode.length - 2) / 2 : 0);
      if (accCode && accCode !== '0x') {
        await checkEq('account ' + tokenId + ' deedAuthority', callField(rpcFn, derived.address, SELECTORS.deedAuthority, '', blockTag, decAddress, 'account.' + tokenId + '.deedAuthority'), cfg.authority);
        await checkEq('account ' + tokenId + ' deedSigner is Ballet', callField(rpcFn, derived.address, SELECTORS.deedSigner, '', blockTag, decAddress, 'account.' + tokenId + '.deedSigner'), BALLET);
        await checkEq('account ' + tokenId + ' deedSignerRevoked is false', callField(rpcFn, derived.address, SELECTORS.deedSignerRevoked, '', blockTag, decBool, 'account.' + tokenId + '.deedSignerRevoked'), 'false');
        const token = await callField(rpcFn, derived.address, SELECTORS.token, '', blockTag, decToken, 'account.' + tokenId + '.token');
        if (token.status === 'read') {
          const ok = token.value.chainId === '1' && token.value.tokenContract === NFT && token.value.tokenId === String(tokenId);
          add('account ' + tokenId + ' token binding', ok ? 'pass' : 'fail', token.value, ok ? null : 'expected (1,' + NFT + ',' + tokenId + ')');
        } else {
          add('account ' + tokenId + ' token binding', 'unavailable', null, token.error);
        }
      }
    }
  }

  const activationVerified = checks.length > 0 && checks.every((c) => c.status === 'pass');
  return { activationVerified, checks, historicalOracleFallback: false };
}

async function blockTimestamp(rpcFn, blockTag) {
  try {
    const block = await rpcFn('eth_getBlockByNumber', [blockTag, false]);
    if (!block || !block.timestamp) return null;
    return parseInt(block.timestamp, 16);
  } catch (e) {
    return null;
  }
}

async function readBytecode(rpcFn, cfg, blockTag, env) {
  const items = {};
  const codeAt = async (address) => {
    if (!address) return null;
    try {
      return await rpcFn('eth_getCode', [address, blockTag]);
    } catch (e) {
      return null;
    }
  };
  const targets = [
    ['implementation', 'EWBUnmintedDeedAccount', cfg.implementation, EXPECTED_RUNTIME_SHA256.EWBUnmintedDeedAccount, EXPECTED_RUNTIME_BYTES.EWBUnmintedDeedAccount],
    ['vault', 'EWBUnmintedRightsVault', cfg.vault, EXPECTED_RUNTIME_SHA256.EWBUnmintedRightsVault, EXPECTED_RUNTIME_BYTES.EWBUnmintedRightsVault],
    ['authority', 'EWBMintingRightsAuthority', cfg.authority, EXPECTED_RUNTIME_SHA256.EWBMintingRightsAuthority, EXPECTED_RUNTIME_BYTES.EWBMintingRightsAuthority],
    ['oracle', 'EWBFloorOracleFresh', cfg.oracle.address, normalizedSha(env && env.DEED_ORACLE_RUNTIME_SHA256), null],
  ];
  for (const [key, name, address, expectedSha, expectedBytes] of targets) {
    if (!address) {
      items[key] = { name, address: null, status: 'unavailable', reason: 'address not configured' };
      continue;
    }
    const code = await codeAt(address);
    if (code === null) {
      items[key] = { name, address, status: 'unavailable', reason: 'bytecode read failed' };
      continue;
    }
    const verified = await verifyRuntime(name, code, expectedSha, expectedBytes);
    items[key] = { address, ...verified };
  }
  return items;
}

async function readAtBlock(env, endpoint, blockParam) {
  const rpcFn = (method, params) => rpc(endpoint, method, params);
  const chain = await rpcFn('eth_chainId', []);
  if (parseInt(chain, 16) !== CHAIN_ID) throw new Error('Alchemy endpoint is not Ethereum Mainnet');
  let blockNumber;
  if (blockParam) {
    if (!/^[0-9]+$/.test(blockParam)) throw new Error('block must be a decimal number');
    blockNumber = Number(blockParam);
    if (!Number.isSafeInteger(blockNumber) || blockNumber <= 0) throw new Error('invalid block number');
  } else {
    const head = await rpcFn('eth_blockNumber', []);
    blockNumber = parseInt(head, 16);
  }
  const blockTag = '0x' + blockNumber.toString(16);
  const block = await rpcFn('eth_getBlockByNumber', [blockTag, false]);
  if (!block || !block.timestamp) throw new Error('block header unavailable');
  const cfg = readConfig(env);
  return { rpcFn, cfg, blockTag, blockNumber, blockTimestamp: parseInt(block.timestamp, 16) };
}

async function handleApi(request, env, url) {
  const routes = new Set([
    '/api/config',
    '/api/oracle',
    '/api/deeds',
    '/api/activation',
    '/api/bytecode',
    '/api/readiness',
  ]);
  if (!routes.has(url.pathname)) return json({ ok: false, error: 'unknown api route: ' + url.pathname }, 404);
  if (request.method !== 'GET') {
    return json({ ok: false, error: 'method not allowed; only GET is answered' }, 405, { allow: 'GET' });
  }
  const selectorCheck = verifySelectors();
  if (url.pathname === '/api/config') {
    return json({
      ok: true,
      service: 'ewb-deed-readiness',
      readOnly: true,
      financialStatus: 'HOLD',
      config: readConfig(env),
      selectorsVerified: selectorCheck.verified,
      selectorsChecked: selectorCheck.checks.length,
      rpc: { provider: 'alchemy', configured: Boolean(rpcEndpoint(env)), publicFallback: false },
      routes: Array.from(routes),
    });
  }
  const endpoint = rpcEndpoint(env);
  if (!endpoint) {
    return retry({
      error: 'Alchemy RPC is not configured. Set ALCHEMY_API_KEY or an Alchemy MAINNET RPC URL as a Worker secret. Public RPC fallback is disabled.',
    });
  }
  const blockParam = url.searchParams.get('block') || (env && env.DEED_PINNED_BLOCK ? String(env.DEED_PINNED_BLOCK).trim() : null);
  try {
    const ctx = await readAtBlock(env, endpoint, blockParam);
    const header = { ok: true, readOnly: true, financialStatus: 'HOLD', chainId: CHAIN_ID, block: ctx.blockNumber, blockTimestamp: ctx.blockTimestamp, selectorsVerified: selectorCheck.verified, historicalOracleFallback: false };
    if (url.pathname === '/api/oracle') return json({ ...header, oracle: await readOracle(ctx.rpcFn, ctx.cfg, ctx.blockTag) });
    if (url.pathname === '/api/deeds') return json({ ...header, deeds: await readDeeds(ctx.rpcFn, ctx.cfg, ctx.blockTag) });
    if (url.pathname === '/api/activation') return json({ ...header, activation: await readActivation(ctx.rpcFn, ctx.cfg, ctx.blockTag) });
    if (url.pathname === '/api/bytecode') return json({ ...header, bytecode: await readBytecode(ctx.rpcFn, ctx.cfg, ctx.blockTag, env) });
    const [oracle, deeds, activation, bytecode] = await Promise.all([
      readOracle(ctx.rpcFn, ctx.cfg, ctx.blockTag),
      readDeeds(ctx.rpcFn, ctx.cfg, ctx.blockTag),
      readActivation(ctx.rpcFn, ctx.cfg, ctx.blockTag),
      readBytecode(ctx.rpcFn, ctx.cfg, ctx.blockTag, env),
    ]);
    return json({ ...header, readiness: { oracle, deeds, activation, bytecode } });
  } catch (e) {
    return retry({ error: 'Read failed: ' + redact(e && e.message ? e.message : e, endpoint.secret) + '. Nothing is shown as zero.' });
  }
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname === '/api' || url.pathname.startsWith('/api/')) {
      return handleApi(request, env, url);
    }
    return json({ ok: true, service: 'ewb-deed-readiness', readOnly: true, financialStatus: 'HOLD', routes: ['/api/config', '/api/oracle', '/api/deeds', '/api/activation', '/api/bytecode', '/api/readiness'] });
  },
};
