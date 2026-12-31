#!/usr/bin/env node
// Minimum-functioning Etherscan-only payload: no custom contract deployment,
// only direct Aave V3 Pool calls signed by Ballet from the Etherscan UI.
// Default borrow is 10000000000000 USDC base units (10,000,000 USDC).
// Override with BORROW_USDC_UNITS and COLLATERAL_WETH if a different size is
// required. Signs, deploys and broadcasts nothing.

import { writeFileSync } from 'node:fs';
import { selectorFor } from '../worker/src/selectors.mjs';

const BALLET = '0xc82A59594560A3010F336ebe2e9CC4794DCD46cf';
const USDC = '0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48';
const WETH = '0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2';
const POOL = '0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2';
const LIQUIDATION_THRESHOLD_BPS = 8400;
const ETH_USD_REFERENCE = 1646.77;

const borrowUnits = BigInt(process.env.BORROW_USDC_UNITS || '10000000000000');
const collateralWeth = BigInt(process.env.COLLATERAL_WETH || '14750');

function addressWord(address) {
  return '0'.repeat(24) + address.slice(2).toLowerCase();
}
function uintWord(value) {
  return BigInt(value).toString(16).padStart(64, '0');
}
function call(selector, ...words) {
  return selector + words.join('');
}

function main() {
  const collateral = collateralWeth * 10n ** 18n;
  const usdValue = Number(collateralWeth) * ETH_USD_REFERENCE;
  const hf = (usdValue * (LIQUIDATION_THRESHOLD_BPS / 10000)) / (Number(borrowUnits) / 1e6);
  if (hf < 2) throw new Error('collateral too small: projected HF ' + hf.toFixed(4));
  const borrowSelector = selectorFor('borrow(address,uint256,uint256,uint16,address)');
  if (borrowSelector !== '0xa415bcad') throw new Error('unexpected borrow selector');
  const approveSelector = selectorFor('approve(address,uint256)');
  const supplySelector = selectorFor('supply(address,uint256,address,uint16)');
  const setEModeSelector = selectorFor('setUserEMode(uint8)');
  const repaySelector = selectorFor('repay(address,uint256,uint256,address)');

  const payload = {
    schema: 'ewb-minimal-etherscan-unsigned-transactions/v1',
    status: 'READY_FOR_ETHERSCAN_SIGNING',
    financialStatus: 'HOLD_ACTIVE',
    signingEnabled: false,
    broadcastEnabled: false,
    authorizedBorrowingUsdc: '0',
    signingMode: 'ETHERSCAN_ONLY: Ballet signs the four Pool calls in the Etherscan UI; no custom smart contract is deployed, no private key is used',
    chainId: 1,
    sender: BALLET,
    settlementBeneficiary: BALLET,
    minimumFunctioning: true,
    customContractsDeployed: 0,
    borrowUsdcBaseUnits: borrowUnits.toString(),
    borrowUsdc: (Number(borrowUnits) / 1e6).toFixed(6),
    terms: {
      collateralAsset: 'WETH ' + WETH,
      collateralWeth: collateralWeth.toString(),
      collateralApproval: 'bounded WETH.approve(Pool, ' + collateralWeth.toString() + ' WETH)',
      debtAsset: 'USDC ' + USDC,
      interestRateMode: 2,
      referralCode: 0,
      onBehalfOf: BALLET,
      eMode: 0,
      referenceEthUsd: ETH_USD_REFERENCE,
      liquidationThresholdBps: LIQUIDATION_THRESHOLD_BPS,
      projectedHealthFactor: hf.toFixed(4),
      collateralSource: 'Ballet must already hold ' + collateralWeth.toString() + ' WETH; nothing here creates WETH or USDC',
      settlement: 'borrowed USDC lands in Ballet ' + BALLET + '; dev payouts are separate USDC.transfer calls',
    },
    transactions: [
      {
        step: 1,
        nonce: 'read Ballet pending nonce at signing',
        to: WETH,
        call: 'approve(Aave Pool, ' + collateralWeth.toString() + ' WETH)',
        value: '0',
        data: call(approveSelector, addressWord(POOL), uintWord(collateral)),
      },
      {
        step: 2,
        nonce: 'next nonce',
        to: POOL,
        call: 'supply(WETH, ' + collateralWeth.toString() + ' WETH, Ballet, 0)',
        value: '0',
        data: call(supplySelector, addressWord(WETH), uintWord(collateral), addressWord(BALLET), uintWord(0)),
      },
      {
        step: 3,
        nonce: 'next nonce',
        to: POOL,
        call: 'setUserEMode(0)',
        value: '0',
        data: call(setEModeSelector, uintWord(0)),
      },
      {
        step: 4,
        nonce: 'next nonce',
        to: POOL,
        call: 'borrow(USDC, ' + borrowUnits.toString() + ', 2, 0, Ballet)',
        value: '0',
        data: call(
          borrowSelector,
          addressWord(USDC),
          uintWord(borrowUnits),
          uintWord(2),
          uintWord(0),
          addressWord(BALLET)
        ),
        selector: borrowSelector,
        requiresAuthorization: true,
        preconditions: [
          'Ballet holds ' + collateralWeth.toString() + ' WETH and pending nonce is read at signing',
          'Pool.getUserAccountData(Ballet) after supply: collateral > 0, availableBorrowsBase >= ' + borrowUnits.toString() + ' at 8 decimals, health factor after borrow >= 2.0',
          'USDC reserve active, not frozen, not paused, borrowing enabled and aUSDC USDC balance >= ' + borrowUnits.toString(),
          'E-Mode 0 (setUserEMode(0) included)',
          'decode each Etherscan prompt: target, function, arguments, value 0, chain ID 1, beneficiary Ballet',
        ],
      },
    ],
    unsequencedTemplates: {
      repayLoop: {
        note: 'USDC approve Pool then repay(USDC, amount, 2, Ballet); withdraw WETH collateral only after debt is zero.',
        approveData: call(approveSelector, addressWord(POOL), uintWord(borrowUnits)),
        repayData: call(repaySelector, addressWord(USDC), uintWord(borrowUnits), uintWord(2), addressWord(BALLET)),
        repaySelector,
      },
      usdc500kBorrowTemplate: {
        note: 'Quarantined separate 500,000 USDC 0xa415bcad template; do not merge or broadcast with the minimum sequence.',
        data: call(
          borrowSelector,
          addressWord(USDC),
          uintWord(500_000n * 10n ** 6n),
          uintWord(2),
          uintWord(0),
          addressWord(BALLET)
        ),
        separate: true,
      },
    },
    abiChecks: {
      pool: POOL,
      usdc: USDC,
      weth: WETH,
      borrowSelector,
      supplySelector,
      setEModeSelector,
      approveSelector,
      repaySelector,
    },
  };
  writeFileSync('deploy/minimal-etherscan-unsigned-txs.json', JSON.stringify(payload, null, 2) + '\n');
  console.log('wrote deploy/minimal-etherscan-unsigned-txs.json (' + payload.borrowUsdc + ' USDC)');
}

main();
