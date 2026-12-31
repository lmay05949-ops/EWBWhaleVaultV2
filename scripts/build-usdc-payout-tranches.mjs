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

  // Delegated route: Ballet holds no collateral and only signs the three
  // borrow transactions; the funded provider supplies WETH collateral and
  // delegates USDC borrowing to Ballet. Borrowed USDC goes to msg.sender Ballet.
  const PROVIDER = (process.env.PROVIDER || '0x0000000000000000000000000000000000000001').toLowerCase();
  const providerIsPlaceholder = !process.env.PROVIDER;
  const USDC_DEBT = '0x72E95b8931767C79bA4EeE721354d6E99a61D004';
  const delegated = {
    schema: 'ewb-usdc-payout-delegated-unsigned-transactions/v1',
    status: providerIsPlaceholder ? 'READY_FOR_EXECUTION_REPLACE_PROVIDER_PLACEHOLDER' : 'READY_FOR_ETHERSCAN_SIGNING',
    financialStatus: 'HOLD_ACTIVE',
    signingEnabled: false,
    broadcastEnabled: false,
    authorizedBorrowingUsdc: '0',
    chainId: 1,
    sender: BALLET,
    settlementBeneficiary: BALLET,
    collateralProvider: PROVIDER,
    collateralProviderIsPlaceholder: providerIsPlaceholder,
    roles: {
      collateralProvider: PROVIDER + ' (delegator) holds the Aave collateral and takes the USDC variable debt via onBehalfOf; Ballet is only the delegatee signer and exclusive USDC beneficiary',
      delegateeSigner: BALLET + ' signs only the three borrow calls as delegatee; msg.sender is Ballet so USDC lands directly in Ballet wallet',
      onBehalfOf: PROVIDER + ' takes the USDC variable debt',
    },
    providerTransactions: [
      {
        to: WETH,
        call: 'approve(Aave Pool, 800 WETH)',
        data: calldata(approveSel, wordAddr(POOL), wordU(collateral)),
        sentBy: 'collateral provider',
      },
      {
        to: POOL,
        call: 'supply(WETH, 800 WETH, provider, 0)',
        data: calldata(supplySel, wordAddr(WETH), wordU(collateral), wordAddr(PROVIDER), wordU(0)),
        sentBy: 'collateral provider',
      },
      {
        to: POOL,
        call: 'setUserEMode(0)',
        data: calldata(eModeSel, wordU(0)),
        sentBy: 'collateral provider',
      },
      {
        to: USDC_DEBT,
        call: 'approveDelegation(Ballet, ' + TOTAL_BASE.toString() + ')',
        data: calldata(selectorFor('approveDelegation(address,uint256)'), wordAddr(BALLET), wordU(TOTAL_BASE)),
        sentBy: 'collateral provider',
        note: 'USDC variable debt delegation to Ballet, exact cap 510,000 USDC',
      },
    ],
    balletBorrowTransactions: TRANCHE_BASE.map((amt, i) => ({
      step: i + 1,
      to: POOL,
      call: 'borrow(USDC, ' + amt.toString() + ', 2, 0, provider)',
      selector: borrowSel,
      amountUsdcBaseUnits: amt.toString(),
      amountUsdcDisplay: (Number(amt) / 1e6).toFixed(6),
      value: '0',
      data: calldata(borrowSel, wordAddr(USDC), wordU(amt), wordU(2), wordU(0), wordAddr(PROVIDER)),
      sentBy: 'Ballet — signs finance only',
      requiresAuthorization: true,
      note: 'USDC is sent to msg.sender = Ballet; debt is on the provider onBehalfOf; provider must have approved USDC borrowAllowance to Ballet >= amount',
    })),
    preSignGates: [
      providerIsPlaceholder ? 'replace placeholder delegator address 0x000…0001 and rebuild with PROVIDER=0x… (delegator must not be Ballet: the delegator holds the Aave collateral and debt position)' : 'delegator set to ' + PROVIDER + ' (holds collateral and debt; Ballet is only the delegatee signer and USDC beneficiary)',
      'collateral provider holds 800 WETH and supplies it to Aave at HF >= 2.0 (min 737.3742 WETH for 510,000 USDC)',
      'provider USDC borrowAllowance(provider, Ballet) >= 510000000000 before borrows',
      'Ballet balance needs no WETH; Ballet only signs the three borrow txs',
      'each borrow decodes: Pool, USDC, raw amount 10000000000 / 100000000000 / 400000000000, mode 2, referral 0, onBehalfOf provider',
    ],
    abiChecks: { pool: POOL, usdc: USDC, weth: WETH, usdcDebt: USDC_DEBT, borrowSelector: borrowSel },
  };
  writeFileSync('deploy/usdc-payout-delegated-unsigned-txs.json', JSON.stringify(delegated, null, 2) + '\n');
  console.log('wrote deploy/usdc-payout-tranches-unsigned-txs.json and delegated payload (10k / 100k / 400k USDC)');
}

main();
