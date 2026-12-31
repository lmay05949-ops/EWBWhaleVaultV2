#!/usr/bin/env node
// Unsigned direct Aave V3 USDC payout tranches: 10,000 / 100,000 / 400,000
// USDC to Ballet. No custom contract; one shared WETH collateral supply sized
// for the combined 510,000 USDC at HF >= 2.0; each borrow calldata is exact.
// Signs, deploys and broadcasts nothing.

import { writeFileSync } from 'node:fs';
import { selectorFor } from '../worker/src/selectors.mjs';

const BALLET = '0xc82A59594560A3010F336ebe2e9CC4794DCD46cf';
const USDC = '0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48';
const WETH = '0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2';
const POOL = '0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2';
const LT_BPS = 8400;
const ETH_USD = 1646.77;
// Raw USDC base units (6 decimals): 10,000 / 100,000 / 400,000 USDC.
const TRANCHE_BASE = [10_000_000_000n, 100_000_000_000n, 400_000_000_000n];
const TOTAL_BASE = TRANCHE_BASE.reduce((a, b) => a + b, 0n);
const TOTAL_USDC = Number(TOTAL_BASE) / 1e6;
const COLLATERAL_WETH = 800n;

function wordAddr(a) {
  return '0'.repeat(24) + a.slice(2).toLowerCase();
}
function wordU(n) {
  return BigInt(n).toString(16).padStart(64, '0');
}
function calldata(sel, ...words) {
  return sel + words.join('');
}

function main() {
  const approveSel = selectorFor('approve(address,uint256)');
  const supplySel = selectorFor('supply(address,uint256,address,uint16)');
  const eModeSel = selectorFor('setUserEMode(uint8)');
  const borrowSel = selectorFor('borrow(address,uint256,uint256,uint16,address)');
  if (borrowSel !== '0xa415bcad') throw new Error('unexpected borrow selector');
  const collateral = COLLATERAL_WETH * 10n ** 18n;
  const hfAfterAll = (Number(COLLATERAL_WETH) * ETH_USD * (LT_BPS / 10000)) / TOTAL_USDC;
  if (hfAfterAll < 2) throw new Error('collateral too small: HF ' + hfAfterAll.toFixed(4));
  const minCollateralWethAll = (TOTAL_USDC * 2) / (ETH_USD * (LT_BPS / 10000));
  const per = TRANCHE_BASE.map((amt) => ({
    usdcBaseUnits: amt.toString(),
    usdcDisplay: (Number(amt) / 1e6).toFixed(6),
    minCollateralWethAtHf2: (((Number(amt) / 1e6) * 2) / (ETH_USD * (LT_BPS / 10000))).toFixed(2),
  }));
  const payload = {
    schema: 'ewb-usdc-payout-tranches-unsigned-transactions/v1',
    status: 'READY_FOR_ETHERSCAN_SIGNING',
    financialStatus: 'HOLD_ACTIVE',
    signingEnabled: false,
    broadcastEnabled: false,
    authorizedBorrowingUsdc: '0',
    chainId: 1,
    sender: BALLET,
    settlementBeneficiary: BALLET,
    signingMode: 'ETHERSCAN_ONLY: Ballet signs each Pool call in Etherscan UI; no custom contract deployed',
    terms: {
      asset: 'USDC ' + USDC,
      interestRateMode: 2,
      referralCode: 0,
      onBehalfOf: BALLET,
      eMode: 0,
      collateralAsset: 'WETH ' + WETH,
      sharedCollateralWeth: COLLATERAL_WETH.toString(),
      referenceEthUsd: ETH_USD,
      liquidationThresholdBps: LT_BPS,
      projectedHealthFactorAfterAllTranches: hfAfterAll.toFixed(4),
      minimumCollateralWethAtHf2: minCollateralWethAll.toFixed(4),
      totalUsdcBaseUnits: TOTAL_BASE.toString(),
      totalUsdcDisplay: TOTAL_USDC.toFixed(6),
      trancheSizesUsdc: per,
      collateralSource: 'Ballet/provider must hold ' + COLLATERAL_WETH.toString() + ' WETH before signing; collateral is not created by the deed',
    },
    baseTransactions: [
      {
        step: 1,
        to: WETH,
        call: 'approve(Aave Pool, ' + COLLATERAL_WETH.toString() + ' WETH)',
        value: '0',
        data: calldata(approveSel, wordAddr(POOL), wordU(collateral)),
        note: 'bounded allowance equal to the collateral; re-read live WETH balance before signing',
      },
      {
        step: 2,
        to: POOL,
        call: 'supply(WETH, ' + COLLATERAL_WETH.toString() + ' WETH, Ballet, 0)',
        value: '0',
        data: calldata(supplySel, wordAddr(WETH), wordU(collateral), wordAddr(BALLET), wordU(0)),
      },
      {
        step: 3,
        to: POOL,
        call: 'setUserEMode(0)',
        value: '0',
        data: calldata(eModeSel, wordU(0)),
      },
    ],
    payoutTransactions: TRANCHE_BASE.map((amt, i) => ({
      step: i + 4,
      to: POOL,
      call: 'borrow(USDC, ' + amt.toString() + ', 2, 0, Ballet)',
      selector: borrowSel,
      amountUsdcBaseUnits: amt.toString(),
      amountUsdcDisplay: (Number(amt) / 1e6).toFixed(6),
      value: '0',
      data: calldata(borrowSel, wordAddr(USDC), wordU(amt), wordU(2), wordU(0), wordAddr(BALLET)),
      requiresAuthorization: true,
      note: 'USDC lands in Ballet; check live health factor >= 2.0 after this borrow before sending the next tranche',
    })),
    preSignGates: [
      're-read Ballet pending nonce at signing; no nonces are claimed',
      'live WETH balance >= ' + COLLATERAL_WETH.toString() + ' WETH; USDC reserve active/unfrozen/not paused with liquidity >= ' + TOTAL_BASE.toString(),
      'after all three borrows projected HF ' + hfAfterAll.toFixed(4) + ' at the reference price; live Aave account data decides',
      'decode each Etherscan prompt: target Pool, asset USDC, amount, mode 2, referral 0, onBehalfOf Ballet',
    ],
    abiChecks: { pool: POOL, usdc: USDC, weth: WETH, borrowSelector: borrowSel, eModeSel, supplySel, approveSel },
  };
  writeFileSync('deploy/usdc-payout-tranches-unsigned-txs.json', JSON.stringify(payload, null, 2) + '\n');
  console.log('wrote deploy/usdc-payout-tranches-unsigned-txs.json (10k / 100k / 400k USDC)');
}

main();
