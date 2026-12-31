#!/usr/bin/env node
// Single-contract deploy plan payload: EWBLienSettlementAdapter only.
// Builds the CREATE (Ballet nonce 716: 715 was the 0.005 ETH transfer at
// 15:30 UTC on 2026-12-31) with provider = Ballet by default, the
// owner bindDeed call, the Ballet Aave setup (50 WETH collateral, WETH
// delegation to the adapter), one drawUSDC call and the repay/release steps.
// Signs, deploys and broadcasts nothing.
//
// Optional env: PROVIDER (default Ballet), EXPIRY, DEADLINE, NONCE.

import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { keccak256 } from '../worker/src/keccak.mjs';
import { selectorFor } from '../worker/src/selectors.mjs';

const BALLET = '0xc82A59594560A3010F336ebe2e9CC4794DCD46cf';
const USDC = '0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48';
const WETH = '0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2';
const WETH_DEBT = '0xeA51d7853EEFb32b6ee06b1C12E6dcCA88Be0fFE';
const POOL = '0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2';
const DEED_ID = '0x0f33fe0857a45ce51343d69f5d8e7f91cf598bf3218722ff56fd2f2937eb24af';
const NONCE = Number(process.env.NONCE || 716);
const EXPIRY = BigInt(process.env.EXPIRY || 1867017600);
const DEADLINE = BigInt(process.env.DEADLINE || 1814400000);
const provider = (process.env.PROVIDER || BALLET).toLowerCase();
const providerIsBallet = provider === BALLET.toLowerCase();

function addrWord(a) {
  return a.replace(/^0x/, '').toLowerCase().padStart(64, '0');
}
function uintWord(v) {
  return BigInt(v).toString(16).padStart(64, '0');
}
function call(sel, ...w) {
  return sel + w.join('');
}
function rlpNonce(n) {
  if (n === 0) return Buffer.from([0x80]);
  let h = n.toString(16);
  if (h.length % 2) h = '0' + h;
  const b = Buffer.from(h, 'hex');
  return b.length === 1 && b[0] < 0x80 ? b : Buffer.concat([Buffer.from([0x80 + b.length]), b]);
}
function createAddress(sender, n) {
  const s = Buffer.from(sender.slice(2), 'hex');
  const p = Buffer.concat([Buffer.from([0x80 + s.length]), s, rlpNonce(n)]);
  const l = Buffer.concat([Buffer.from([0xc0 + p.length]), p]);
  const h = keccak256(new Uint8Array(l));
  return '0x' + Buffer.from(h.slice(12)).toString('hex');
}

function main() {
  const hex = readFileSync('deploy/creation-bytecode/EWBLienSettlementAdapter.hex', 'utf8')
    .replace(/\s+/g, '')
    .replace(/^0x/, '');
  const bytes = Buffer.from(hex, 'hex');
  const adapter = createAddress(BALLET, NONCE);
  const approveSel = selectorFor('approve(address,uint256)');
  const supplySel = selectorFor('supply(address,uint256,address,uint16)');
  const eModeSel = selectorFor('setUserEMode(uint8)');
  const delegateSel = selectorFor('approveDelegation(address,uint256)');
  const bindSel = selectorFor('bindDeed(bytes32,uint256)');
  const drawSel = selectorFor('drawUSDC(uint256,uint256,uint256)');
  if (drawSel !== '0x5d263eb8') throw new Error('unexpected drawUSDC selector ' + drawSel);
  const transferSel = selectorFor('transfer(address,uint256)');
  const repaySel = selectorFor('repayWETH(uint256)');
  const releaseSel = selectorFor('release()');

  const collateralWei = 50n * 10n ** 18n;
  const capWei = 20n * 10n ** 18n;
  const minUsdc = 30_000n * 10n ** 6n;

  const transactions = [];
  let nonce = NONCE;
  let step = 1;
  const add = (tx) => transactions.push({ step: step++, nonce: nonce++, from: 'Ballet', value: '0', ...tx });

  add({
    to: null,
    call: 'CREATE EWBLienSettlementAdapter(provider)',
    args: [provider],
    data: '0x' + hex + addrWord(provider),
    returns: adapter,
    note: 'the one and only deployment; owner is set to Ballet by the constructor, provider = ' + provider,
  });
  add({
    to: adapter,
    call: 'bindDeed(deedId, expiry)',
    data: call(bindSel, DEED_ID.replace(/^0x/, ''), uintWord(EXPIRY)),
    note: 'records the #761/#871 deed (630 ETH face, 730-day minimum); both rights must be unminted',
  });
  const setup = [
    { to: WETH, call: 'approve(Aave Pool, 50 WETH)', data: call(approveSel, addrWord(POOL), uintWord(collateralWei)) },
    {
      to: POOL,
      call: 'supply(WETH, 50 WETH, ' + (providerIsBallet ? 'Ballet' : 'provider') + ', 0)',
      data: call(supplySel, addrWord(WETH), uintWord(collateralWei), addrWord(provider), uintWord(0)),
    },
    { to: POOL, call: 'setUserEMode(0)', data: call(eModeSel, uintWord(0)) },
    { to: WETH_DEBT, call: 'approveDelegation(adapter, 20 WETH)', data: call(delegateSel, addrWord(adapter), uintWord(capWei)) },
  ];
  if (providerIsBallet) {
    for (const s of setup) add({ to: s.to, call: s.call, data: s.data, note: 'Aave position setup (collateral 50 WETH, HF 2.1 at 20 WETH debt)' });
  }
  add({
    to: adapter,
    call: 'drawUSDC(20 WETH, 30000000000 USDC min, deadline ' + DEADLINE.toString() + ')',
    data: call(drawSel, uintWord(capWei), uintWord(minUsdc), uintWord(DEADLINE)),
    note: 'borrows 20 WETH on behalf of the provider via its delegation, swaps on the fixed 0.05% pool, sends USDC to Ballet',
  });
  add({ to: WETH, call: 'transfer(adapter, amountWeth)', data: call(transferSel, addrWord(adapter), uintWord(capWei)), note: 'repay template: send WETH equal to the debt' });
  add({ to: adapter, call: 'repayWETH(20 WETH)', data: call(repaySel, uintWord(capWei)), note: 'repay template: repays the provider WETH debt' });
  add({ to: adapter, call: 'release()', data: releaseSel, note: 'only after expiry (1867017600) and zero debt' });

  const payload = {
    schema: 'ewb-single-adapter-deploy-unsigned-transactions/v1',
    status: 'UNSIGNED_AWAITING_OWNER_CONFIRMATION',
    financialStatus: 'HOLD_ACTIVE',
    chainId: 1,
    owner: BALLET,
    sender: BALLET,
    provider,
    note: 'One smart-contract deployment only (EWBLienSettlementAdapter). No deed vault, no authority, no ERC-6551 accounts, no second contract.',
    contract: {
      name: 'EWBLienSettlementAdapter',
      source: 'contracts/EWBLienSettlementAdapter.sol',
      creationBytes: bytes.length,
      creationSha256: createHash('sha256').update(bytes).digest('hex'),
      compiler: { solc: '0.8.19', optimizerRuns: 200, evmVersion: 'paris', viaIr: false, bytecodeHash: 'ipfs' },
      constructorArguments: [{ type: 'address', name: 'provider_', value: provider }],
      constructorArgsAbiEncoded: '0x' + addrWord(provider),
      predictedAddress: adapter,
      nonce: NONCE,
      etherscanStandardJson: 'deploy/verification/EWBLienSettlementAdapter.standard.json',
      etherscanAbi: 'deploy/verification/abi/EWBLienSettlementAdapter.json',
    },
    terms: {
      capWeth: '20',
      collateralWethSuggested: '50',
      minHealthFactor: '2.0',
      deedFaceEth: '630',
      rights: [761, 871],
      termDays: 730,
      swapRouter: '0xE592427A0AEce92De3Edee1F18E0157C05861564',
      swapFee: 500,
      usdcRecipient: BALLET,
      deedExpiry: EXPIRY.toString(),
      drawDeadline: DEADLINE.toString(),
    },
    providerSetup: providerIsBallet ? [] : setup.map((s) => ({ ...s, sentBy: 'provider' })),
    transactions,
    limits: [
      'cap is a constant 20 WETH (about 32k USDC at current price) - the adapter does not cover a 510,000 USDC draw without a new deployment',
      'enforcement is local to the adapter: bindDeed records deedId/expiry, drawUSDC requires both rights unminted and HF >= 2.0 before/after, release requires expiry and zero WETH debt',
      'the adapter does not lock a vault or an ERC-6551 account; another pledge is not blocked on chain',
    ],
  };
  writeFileSync('deploy/adapter-single-deploy-unsigned-txs.json', JSON.stringify(payload, null, 2) + '\n');
  writeFileSync(
    'deploy/adapter-create-raw-tx.json',
    JSON.stringify(
      {
        schema: 'ewb-adapter-create-raw-transaction/v1',
        chainId: 1,
        from: BALLET,
        to: null,
        nonce: NONCE,
        value: '0x0',
        gas: '0x1e8480',
        data: '0x' + hex + addrWord(provider),
        creationBytecodeBytes: bytes.length,
        creationBytecodeSha256: createHash('sha256').update(bytes).digest('hex'),
        constructorArgsAbiEncoded: '0x' + addrWord(provider),
        predictedContractAddress: adapter,
        note: 'Single EWBLienSettlementAdapter CREATE: bytecode + constructor(address provider_ = Ballet). Sign in Ballet wallet (chain 1, value 0) and broadcast the signed raw tx on https://etherscan.io/pushTx.',
      },
      null,
      2
    ) + '\n'
  );
  writeFileSync('deploy/adapter-initcode.hex', '0x' + hex + addrWord(provider) + '\n');
  console.log('single adapter predicted at nonce ' + NONCE + ': ' + adapter);
}

main();
