#!/usr/bin/env node
// Build the executable unsigned payload for the 20 WETH deed-backed Aave
// facility with a source-level leverage loop: the 15-step deed-only sequence
// from deploy/deed-only-unsigned-txs.json, EWBAaveDrawdownBridge deployment at
// nonce 730, authority.setRecorder(bridge), WETH collateral supply and WETH
// credit delegation, then four 5 WETH draw-and-resupply tranches. Every draw
// is checked in-contract for health factor >= 2.0 before and after the borrow.
// Signs, deploys and broadcasts nothing; writes JSON only.
//
// Usage: node scripts/build-weth-facility-payload.mjs
// Optional env: PROVIDER (defaults to Ballet), COLLATERAL_WETH (defaults to 35).

import { execSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { keccak256 } from '../worker/src/keccak.mjs';
import { selectorFor } from '../worker/src/selectors.mjs';

const BALLET = '0xc82A59594560A3010F336ebe2e9CC4794DCD46cf';
const USDC = '0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48';
const WETH = '0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2';
const WETH_DEBT = '0xeA51d7853EEFb32b6ee06b1C12E6dcCA88Be0fFE';
const POOL = '0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2';
const ORACLE = '0x5a82a37899219f58cBd21D7F1873554eb5A21bEe';
const REGISTRY = '0x000000006551c19487814612e58FE06813775758';
const NFT = '0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4';
const DEED_ID = '0x0f33fe0857a45ce51343d69f5d8e7f91cf598bf3218722ff56fd2f2937eb24af';
const PURPOSE = 'EWB minting-rights deed: unminted rights 761 and 871, 315 ETH each, 630 ETH combined, 730 days';
const FACILITY_WETH = 20;
const MIN_HEALTH_FACTOR = 2;
const LIQUIDATION_THRESHOLD_BPS = 8400;
const TRANCHES = 4;
const TRANCHES_AMOUNT_WETH = 5;

const provider = process.env.PROVIDER || BALLET;
const collateralWeth = BigInt(process.env.COLLATERAL_WETH || '35');

function addressWord(address) {
  return '0'.repeat(24) + address.slice(2).toLowerCase();
}

function uintWord(value) {
  return BigInt(value).toString(16).padStart(64, '0');
}

function rlpNonce(nonce) {
  if (nonce === 0) return Buffer.from([0x80]);
  let hex = nonce.toString(16);
  if (hex.length % 2) hex = '0' + hex;
  const bytes = Buffer.from(hex, 'hex');
  if (bytes.length === 1 && bytes[0] < 0x80) return bytes;
  return Buffer.concat([Buffer.from([0x80 + bytes.length]), bytes]);
}

function createAddress(sender, nonce) {
  const s = Buffer.from(sender.slice(2), 'hex');
  const payload = Buffer.concat([Buffer.from([0x80 + s.length]), s, rlpNonce(nonce)]);
  const list = Buffer.concat([Buffer.from([0xc0 + payload.length]), payload]);
  const hash = keccak256(new Uint8Array(list));
  return '0x' + Buffer.from(hash.slice(12)).toString('hex');
}

function data(selector, ...words) {
  return selector + words.join('');
}

function main() {
  const manifest = JSON.parse(readFileSync('deploy/deed-only-deployment-manifest.json', 'utf8'));
  const deedTxs = JSON.parse(readFileSync('deploy/deed-only-unsigned-txs.json', 'utf8'));
  const predicted = manifest.predictedAtNonce715;
  for (const [name, nonce] of [
    ['implementation', 715],
    ['vault', 716],
    ['authority', 717],
  ]) {
    const computed = createAddress(BALLET, nonce);
    if (computed.toLowerCase() !== predicted[name].toLowerCase()) {
      throw new Error('CREATE prediction mismatch for ' + name + ': ' + computed);
    }
  }

  const bridgeBytecode = execSync(
    'forge inspect contracts/EWBAaveDrawdownBridge.sol:EWBAaveDrawdownBridge bytecode',
    { encoding: 'utf8' }
  ).trim();
  const bridgeRuntime = execSync(
    'forge inspect contracts/EWBAaveDrawdownBridge.sol:EWBAaveDrawdownBridge deployedBytecode',
    { encoding: 'utf8' }
  ).trim();
  if (!bridgeBytecode.startsWith('0x') || !bridgeRuntime.startsWith('0x')) {
    throw new Error('forge inspect returned no bridge bytecode');
  }
  const bridgeHex = bridgeBytecode.replace(/^0x/, '');
  const wrapped = '0x' + bridgeHex;
  const lines = [];
  for (let i = 0; i < wrapped.length; i += 120) lines.push(wrapped.slice(i, i + 120));
  writeFileSync('deploy/creation-bytecode/EWBAaveDrawdownBridge.hex', lines.join('\n') + '\n');
  const bridgeRuntimeBytes = Buffer.from(bridgeRuntime.slice(2), 'hex');

  const bridgeNonce = 730;
  const bridgeAddress = createAddress(BALLET, bridgeNonce);
  const bridgeInitcode =
    bridgeBytecode + addressWord(provider) + addressWord(predicted.implementation) + addressWord(predicted.authority);

  const collateralWei = collateralWeth * 10n ** 18n;
  const facilityWei = BigInt(FACILITY_WETH) * 10n ** 18n;
  const trancheWei = BigInt(TRANCHES_AMOUNT_WETH) * 10n ** 18n;
  const maxUint = (1n << 256n) - 1n;
  if (collateralWeth < 33n) {
    throw new Error('COLLATERAL_WETH below 33 WETH: the 4th 5 WETH draw would leave HF under 2.0 at 84% LT');
  }
  if (TRANCHES * TRANCHES_AMOUNT_WETH !== FACILITY_WETH) {
    throw new Error('tranches must sum to the 20 WETH facility');
  }

  const transactions = deedTxs.transactions.map((t) => ({ ...t }));
  const add = (tx) => {
    transactions.push(tx);
    return tx;
  };
  let nonce = bridgeNonce;

  add({
    step: 16,
    nonce: nonce++,
    to: null,
    call: 'CREATE EWBAaveDrawdownBridge(provider, implementation, authority)',
    args: [provider, predicted.implementation, predicted.authority],
    value: '0',
    data: bridgeInitcode,
    returns: bridgeAddress,
    note: 'enforces the 20 WETH cap, 730-day term, HF >= 2.0 before and after every draw, delegation to this bridge and settlement to Ballet',
  });
  add({
    step: 17,
    nonce: nonce++,
    to: predicted.authority,
    call: 'setRecorder(bridge)',
    value: '0',
    data: data(selectorFor('setRecorder(address)'), addressWord(bridgeAddress)),
    note: 'requires provider WETH variable debt == 0; enables recordDraw/recordRepay and release gating',
  });
  add({
    step: 18,
    nonce: nonce++,
    to: WETH,
    call: 'approve(Aave Pool, collateral + 20 WETH bounded allowance)',
    value: '0',
    data: data(
      selectorFor('approve(address,uint256)'),
      addressWord(POOL),
      uintWord(collateralWei + facilityWei)
    ),
    note: 'bounded WETH allowance: initial collateral plus the 20 WETH recycled resupply; nothing extra can be pulled by the Pool',
  });
  add({
    step: 19,
    nonce: nonce++,
    to: POOL,
    call: 'supply(WETH, initialCollateralWeth, provider, 0)',
    value: '0',
    data: data(
      selectorFor('supply(address,uint256,address,uint16)'),
      addressWord(WETH),
      uintWord(collateralWei),
      addressWord(provider),
      uintWord(0)
    ),
    args: ['initialCollateralWeth=' + collateralWeth.toString()],
    note: 'collateral is supplied by the provider; the deed face (630 ETH) is never Aave collateral',
  });
  add({
    step: 20,
    nonce: nonce++,
    to: WETH_DEBT,
    call: 'approveDelegation(bridge, 20 WETH)',
    value: '0',
    data: data(selectorFor('approveDelegation(address,uint256)'), addressWord(bridgeAddress), uintWord(facilityWei)),
    note: 'WETH credit delegation to the bridge on the WETH variable debt token',
  });

  const leverage = [];
  let collateralBase = Number(collateralWeth);
  let debt = 0;
  let stepNo = 21;
  for (let i = 1; i <= TRANCHES; i++) {
    const drawNonce = nonce++;
    const drawStep = stepNo++;
    const hfBefore = debt === 0 ? null : ((collateralBase * (LIQUIDATION_THRESHOLD_BPS / 10000)) / debt).toFixed(4);
    debt += TRANCHES_AMOUNT_WETH;
    const hfAfter = ((collateralBase * (LIQUIDATION_THRESHOLD_BPS / 10000)) / debt).toFixed(4);
    if (Number(hfAfter) < MIN_HEALTH_FACTOR) {
      throw new Error('tranche ' + i + ' would drop HF below 2.0: ' + hfAfter);
    }
    add({
      step: drawStep,
      nonce: drawNonce,
      to: bridgeAddress,
      call: 'drawWETH(5 WETH)',
      value: '0',
      data: data(selectorFor('drawWETH(uint256)'), uintWord(trancheWei)),
      projectedHealthFactorBefore: hfBefore,
      projectedHealthFactorAfter: hfAfter,
      note: 'bridge checks delegation >= amount, collateral > 0, HF >= 2.0 before and after, records the draw on the authority and transfers the WETH to Ballet',
    });
    const supplyNonce = nonce++;
    const supplyStep = stepNo++;
    collateralBase += TRANCHES_AMOUNT_WETH;
    add({
      step: supplyStep,
      nonce: supplyNonce,
      to: POOL,
      call: 'supply(WETH, 5 WETH, provider, 0)',
      value: '0',
      data: data(
        selectorFor('supply(address,uint256,address,uint16)'),
        addressWord(WETH),
        uintWord(trancheWei),
        addressWord(provider),
        uintWord(0)
      ),
      note: 'leverage resupply: the drawn WETH is returned to Aave as collateral for the provider',
    });
    leverage.push({
      tranche: i,
      drawStep,
      drawNonce,
      supplyStep,
      supplyNonce,
      trancheWeth: TRANCHES_AMOUNT_WETH,
      debtWethAfter: debt,
      collateralWethAfter: collateralBase,
      projectedHealthFactorAfterDraw: hfAfter,
      projectedHealthFactorAfterResupply: ((collateralBase * (LIQUIDATION_THRESHOLD_BPS / 10000)) / debt).toFixed(4),
    });
  }

  const usdcBorrowSelector = selectorFor('borrow(address,uint256,uint256,uint16,address)');
  if (usdcBorrowSelector !== '0xa415bcad') throw new Error('unexpected borrow selector: ' + usdcBorrowSelector);
  const usdcBorrowAmount = 500_000n * 10n ** 6n;
  const usdcBorrowData = data(
    usdcBorrowSelector,
    addressWord(USDC),
    uintWord(usdcBorrowAmount),
    uintWord(2),
    uintWord(0),
    addressWord(provider)
  );
  const payload = {
    schema: 'ewb-weth-facility-unsigned-transactions/v1',
    status: 'READY_FOR_EXECUTION_AWAITING_SIGNATURE',
    financialStatus: 'HOLD_ACTIVE',
    signingEnabled: false,
    broadcastEnabled: false,
    authorizedBorrowingWeth: '0',
    chainId: 1,
    sender: BALLET,
    provider,
    deedId: DEED_ID,
    terms: {
      asset: 'WETH',
      facilityCapWeth: FACILITY_WETH,
      initialFacilityWeth: FACILITY_WETH,
      termDays: 730,
      minimumHealthFactor: '2.0',
      declaredDeedFaceEth: 630,
      perRightFaceEth: 315,
      oracle: ORACLE,
      collection: NFT,
      rights: [761, 871],
      rightsHex: ['0x2f9', '0x367'],
      settlement: BALLET,
      purpose: PURPOSE,
    },
    leveragePlan: {
      sourceLevelLeverage: true,
      initialEquityCollateralWeth: collateralWeth.toString(),
      tranches: TRANCHES,
      trancheWeth: TRANCHES_AMOUNT_WETH,
      totalDebtWeth: FACILITY_WETH,
      finalCollateralWeth: (Number(collateralWeth) + FACILITY_WETH).toString(),
      finalProjectedHealthFactor: (
        ((Number(collateralWeth) + FACILITY_WETH) * (LIQUIDATION_THRESHOLD_BPS / 10000)) / FACILITY_WETH
      ).toFixed(4),
      liquidationThresholdBps: LIQUIDATION_THRESHOLD_BPS,
      note: 'Recycling each drawn WETH back into Aave collateral raises leverage on the provider equity; it does not create equity. Every draw is gated in-contract at HF >= 2.0 before and after the borrow; projections use the 84% WETH liquidation threshold and live Aave state decides the actual check.',
      tranchesDetail: leverage,
    },
    predicted: {
      implementation: predicted.implementation,
      vault: predicted.vault,
      authority: predicted.authority,
      account761: predicted.account761,
      account871: predicted.account871,
      bridge: bridgeAddress,
      bridgeCreationBytes: bridgeHex.length / 2,
      bridgeCreationSha256: createHash('sha256').update(Buffer.from(bridgeHex, 'hex')).digest('hex'),
      bridgeRuntimeBytes: bridgeRuntimeBytes.length,
      bridgeRuntimeSha256: createHash('sha256').update(bridgeRuntimeBytes).digest('hex'),
      bridgeCreationBytecodeFile: 'deploy/creation-bytecode/EWBAaveDrawdownBridge.hex',
    },
    nonceAtPreparation: 715,
    warning: 'Nonces assume Ballet pending nonce 715 and every earlier step included in order. The four draw and resupply steps (authorized borrowing) require owner authorization before signing; re-read the pending nonce at signing. Nothing here is signed or broadcast.',
    transactions,
    repayLoop: {
      note: 'Send the WETH owed to the bridge, then call repayWETH; the bridge approves the Pool, repays variable WETH debt for provider, records the repayment on the authority and release stays gated until WETH debt and USDC outstanding are zero and expiry is reached.',
      steps: [
        {
          to: WETH,
          call: 'transfer(bridge, amountWeth)',
          data: data(selectorFor('transfer(address,uint256)'), addressWord(bridgeAddress), uintWord(facilityWei)),
          exampleAmountWeth: FACILITY_WETH,
        },
        {
          to: bridgeAddress,
          call: 'repayWETH(amountWeth)',
          data: data(selectorFor('repayWETH(uint256)'), uintWord(facilityWei)),
          exampleAmountWeth: FACILITY_WETH,
        },
      ],
      release: 'Ballet calls authority.release() after expiry and zero debt, then vault.unlockDeedRights(1)',
    },
    separateUsdcBorrowTemplate: {
      note: 'Separate direct Aave V3 USDC borrow option (500,000 USDC) outside the 20 WETH bridge loop. msg.sender must be the provider or hold USDC borrowAllowance >= 500000000000 on behalf of onBehalfOf; collateral and health factor >= 2.0 must already exist; not included in the nonce sequence above.',
      to: POOL,
      call: 'borrow(USDC, 500000000000, 2, 0, provider)',
      from: 'provider or approved delegatee',
      onBehalfOf: provider,
      selector: usdcBorrowSelector,
      data: usdcBorrowData,
      dryRun: 'eth_call the borrow calldata from the sender against the Pool and require no revert before any signing',
    },
    abiChecks: {
      usdc: USDC,
      registry: REGISTRY,
      drawSelector: selectorFor('drawWETH(uint256)'),
      repaySelector: selectorFor('repayWETH(uint256)'),
    },
  };
  writeFileSync('deploy/weth-facility-unsigned-txs.json', JSON.stringify(payload, null, 2) + '\n');
  console.log('bridge predicted at nonce ' + bridgeNonce + ': ' + bridgeAddress);
  console.log('wrote deploy/weth-facility-unsigned-txs.json (' + transactions.length + ' transactions)');
}

main();
