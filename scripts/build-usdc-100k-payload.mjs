#!/usr/bin/env node
// Build the separate unsigned payload for a 100,000 USDC Aave V3 direct
// drawdown on a funded collateral account, with Ballet as collateral owner,
// debtor and sole settlement beneficiary, E-Mode 0 forced, and the 500,000
// USDC borrow kept as a clearly separated optional template. Does not touch
// weth-facility-unsigned-txs.json. Signs, deploys and broadcasts nothing.
//
// Usage: node scripts/build-usdc-100k-payload.mjs
// Optional env: PROVIDER (defaults to Ballet), COLLATERAL_WETH (defaults to 160).

import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { selectorFor } from '../worker/src/selectors.mjs';

const BALLET = '0xc82A59594560A3010F336ebe2e9CC4794DCD46cf';
const USDC = '0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48';
const WETH = '0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2';
const USDC_DEBT = '0x72E95b8931767C79bA4EeE721354d6E99a61D004';
const POOL = '0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2';
const EWB_NFT = '0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4';

const provider = process.env.PROVIDER || BALLET;
const collateralWeth = BigInt(process.env.COLLATERAL_WETH || '160');
const drawUsdc = 100_000n * 10n ** 6n;
const bigUsdc = 500_000n * 10n ** 6n;
const LIQUIDATION_THRESHOLD_BPS = 8400;
const ETH_USD_REFERENCE = 1646.77; // live read referenced by the owner; re-read at signing

function addressWord(address) {
  return '0'.repeat(24) + address.slice(2).toLowerCase();
}

function uintWord(value) {
  return BigInt(value).toString(16).padStart(64, '0');
}

function call(selector, ...words) {
  return selector + words.join('');
}

function sha256FileHex(file) {
  const text = readFileSync(file, 'utf8').replace(/\s+/g, '');
  const bytes = Buffer.from(text.replace(/^0x/, ''), 'hex');
  return { bytes: bytes.length, sha256: createHash('sha256').update(bytes).digest('hex') };
}

function main() {
  const hashes = JSON.parse(readFileSync('deploy/deed-runtime-hashes.json', 'utf8'));
  const bridge = sha256FileHex('deploy/creation-bytecode/EWBAaveDrawdownBridge.hex');

  const collateralWei = collateralWeth * 10n ** 18n;
  const collateralValueUsd = Number(collateralWeth) * ETH_USD_REFERENCE;
  const collateralEffectiveUsd = collateralValueUsd * (LIQUIDATION_THRESHOLD_BPS / 10000);
  const projectedHf = collateralEffectiveUsd / 100_000;
  if (projectedHf < 2) {
    throw new Error('collateral too small: projected HF ' + projectedHf.toFixed(4));
  }
  const minCollateralAtReference = (100_000 * 2) / (ETH_USD_REFERENCE * (LIQUIDATION_THRESHOLD_BPS / 10000));
  const minCollateral500k = (500_000 * 2) / (ETH_USD_REFERENCE * (LIQUIDATION_THRESHOLD_BPS / 10000));

  const borrowSelector = selectorFor('borrow(address,uint256,uint256,uint16,address)');
  if (borrowSelector !== '0xa415bcad') throw new Error('unexpected borrow selector: ' + borrowSelector);
  const repaySelector = selectorFor('repay(address,uint256,uint256,address)');
  const approveSelector = selectorFor('approve(address,uint256)');
  const supplySelector = selectorFor('supply(address,uint256,address,uint16)');
  const setEModeSelector = selectorFor('setUserEMode(uint8)');
  const withdrawSelector = selectorFor('withdraw(address,uint256)');
  const approveDelegationSelector = selectorFor('approveDelegation(address,uint256)');

  const borrow100k = call(
    borrowSelector,
    addressWord(USDC),
    uintWord(drawUsdc),
    uintWord(2),
    uintWord(0),
    addressWord(provider)
  );
  const borrow500k = call(
    borrowSelector,
    addressWord(USDC),
    uintWord(bigUsdc),
    uintWord(2),
    uintWord(0),
    addressWord(provider)
  );

  const payload = {
    schema: 'ewb-usdc-100k-unsigned-transactions/v1',
    status: 'READY_FOR_EXECUTION_AWAITING_SIGNATURE',
    financialStatus: 'HOLD_ACTIVE',
    signingEnabled: false,
    broadcastEnabled: false,
    authorizedBorrowingUsdc: '0',
    authorizedBorrowingWeth: '0',
    chainId: 1,
    sender: BALLET,
    settlementBeneficiary: BALLET,
    purpose: '100,000 USDC Aave V3 direct variable-rate drawdown on a funded collateral account; separate from the 20 WETH deed facility payload',
    separateFrom: 'deploy/weth-facility-unsigned-txs.json',
    directPoolOnly: true,
    noWrapper: 'Direct Aave V3 Pool calls only: no custom pool-deposit/withdraw wrapper exists or is deployed on the borrow path',
    devPayout:
      'The borrowed USDC lands in Ballet ' +
      BALLET +
      ' first; any dev payment is a separate USDC.transfer(dev, tranche) afterwards, outside this Pool sequence',
    eMode: 0,
    fundingInputs: {
      collateralAccount: provider,
      onBehalfOf: provider,
      collateralAsset: 'WETH ' + WETH,
      collateralAmountWeth: collateralWeth.toString(),
      collateralApproval: 'bounded WETH.approve(Pool, ' + collateralWeth.toString() + ' WETH)',
      collateralSource: 'the collateral account must already hold the WETH supplied here; nothing in this payload creates WETH or USDC',
      debtAsset: 'USDC ' + USDC,
      variableDebtToken: USDC_DEBT,
      drawAmountUsdc: drawUsdc.toString(),
      interestRateMode: 2,
      referralCode: 0,
      creditDelegationRequired: false,
      creditDelegationNote: 'direct borrow: msg.sender == onBehalfOf == ' + provider + '; if a delegatee is used instead, that delegatee must hold USDC borrowAllowance on variableDebtUSDC for onBehalfOf >= ' + drawUsdc.toString() + ' via approveDelegation(delegatee, ' + drawUsdc.toString() + ')',
      eModeNote: 'E-Mode is forced to 0 (setUserEMode(0)) so no e-category is relied on for USDC borrowing',
      settlement: 'msg.sender receives the borrowed USDC; settlement beneficiary/wallet is ' + BALLET,
    },
    collateralCheck: {
      referenceEthUsd: ETH_USD_REFERENCE,
      liquidationThresholdBps: LIQUIDATION_THRESHOLD_BPS,
      projectedHealthFactorAt100k: projectedHf.toFixed(4),
      minimumCollateralFor100kAtReference: minCollateralAtReference.toFixed(2) + ' WETH',
      minimumCollateralFor500kAtReference: minCollateral500k.toFixed(2) + ' WETH',
      note: 'Aave computes health factor from live collateral value, liquidation threshold and debt; re-read Pool.getUserAccountData(provider) and the USDC reserve state before signing. Target HF floor is 2.0.',
    },
    transactions: [
      {
        step: 1,
        nonce: 'read pending nonce at signing',
        to: WETH,
        call: 'approve(Aave Pool, bounded collateral WETH)',
        value: '0',
        data: call(approveSelector, addressWord(POOL), uintWord(collateralWei)),
        note: 'bounded allowance equal to the supplied collateral; nothing extra can be pulled',
      },
      {
        step: 2,
        nonce: 'next nonce',
        to: POOL,
        call: 'supply(WETH, collateralWeth, provider, 0)',
        value: '0',
        data: call(
          supplySelector,
          addressWord(WETH),
          uintWord(collateralWei),
          addressWord(provider),
          uintWord(0)
        ),
      },
      {
        step: 3,
        nonce: 'next nonce',
        to: POOL,
        call: 'setUserEMode(0)',
        value: '0',
        data: call(setEModeSelector, uintWord(0)),
        note: 'explicitly leaves E-Mode 0; no e-category is assumed for USDC borrowing',
      },
      {
        step: 4,
        nonce: 'next nonce',
        to: POOL,
        call: 'borrow(USDC, 100000000000, 2, 0, provider)',
        value: '0',
        data: borrow100k,
        selector: borrowSelector,
        amountUsdc: drawUsdc.toString(),
        requiresAuthorization: true,
        preconditions: [
          'Pool.getUserAccountData(provider): collateral > 0, availableBorrowsBase >= 100000e8 (8 decimals USD base) and health factor after borrow >= 2.0',
          'USDC reserve: active, not frozen, not paused, borrowing enabled, aToken USDC balance >= 100000000000',
          'no existing variableDebtUSDC delegation is required for the direct route; if borrowed through a delegatee, borrowAllowance(provider, delegatee) >= 100000000000',
          'eth_call the exact borrow calldata before asking Ballet to sign',
        ],
        note: 'msg.sender receives 100,000 USDC; onBehalfOf (provider) takes variable USDC debt; beneficiary routing is Ballet',
      },
    ],
    preSignGates: [
      'Ballet live WETH balance >= ' + collateralWeth.toString() + ' WETH before step 1',
      're-read Ballet pending nonce at signing; the payload claims no fixed nonce',
      'decode the four Ballet transactions and confirm: WETH.approve(Pool, ' + collateralWeth.toString() + ' WETH), Pool.supply(WETH, ' + collateralWeth.toString() + ' WETH, Ballet, 0), Pool.setUserEMode(0), Pool.borrow(USDC, 100000000000, 2, 0, Ballet)',
      'Aave live checks: USDC reserve active/not frozen/not paused/borrowing enabled, aUSDC underlying balance >= 100000000000, borrower health factor after the draw >= 2.0, E-Mode 0',
      'fork-preflight owner gate: APPROVED_ACTIVATION_IMPLEMENTATION set to the deployed implementation and the activation workflow green before any signing',
      'keep usdc500kBorrowTemplate unsequenced and out of the signed set',
    ],
    unsequencedTemplates: {
      repayLoop: {
        note: 'USDC repay loop: approve the Pool for the repayment amount, repay variable USDC debt for provider, and only then withdraw collateral. Released collateral is only available once health factor allows.',
        steps: [
          {
            to: USDC,
            call: 'approve(Pool, amountUsdc)',
            data: call(approveSelector, addressWord(POOL), uintWord(drawUsdc)),
            exampleAmountUsdc: drawUsdc.toString(),
          },
          {
            to: POOL,
            call: 'repay(USDC, amountUsdc, 2, provider)',
            data: call(repaySelector, addressWord(USDC), uintWord(drawUsdc), uintWord(2), addressWord(provider)),
            selector: repaySelector,
            exampleAmountUsdc: drawUsdc.toString(),
          },
          {
            to: POOL,
            call: 'withdraw(WETH, collateralWeth)',
            data: call(withdrawSelector, addressWord(WETH), uintWord(collateralWei)),
            selector: withdrawSelector,
            note: 'only after USDC debt is fully repaid',
          },
        ],
      },
      creditDelegationOption: {
        note: 'Alternative delegated route only: provider calls approveDelegation on variableDebtUSDC for a named delegatee with exact cap 100,000 USDC; the delegatee then calls borrow(USDC, 100000000000, 2, 0, provider). Not included in the direct transaction list above.',
        to: USDC_DEBT,
        call: 'approveDelegation(delegatee, 100000000000)',
        selector: approveDelegationSelector,
        capUsdc: drawUsdc.toString(),
        delegatee: 'NOT_SET (owner must name the delegatee before building this variant)',
        dataTemplate: approveDelegationSelector + 'DELEGATEE_ADDRESS_WORD' + uintWord(drawUsdc),
      },
      usdc500kBorrowTemplate: {
        note: 'Optional separate 500,000 USDC 0xa415bcad borrow template; NOT part of the 100,000 USDC transaction list and NOT to be broadcast with it. Requires collateral for $500,000 at HF >= 2.0 (approximately ' + minCollateral500k.toFixed(2) + ' WETH at the reference price). Quarantined/unsequenced.',
        to: POOL,
        call: 'borrow(USDC, 500000000000, 2, 0, provider)',
        selector: borrowSelector,
        amountUsdc: bigUsdc.toString(),
        data: borrow500k,
        separate: true,
      },
      devPayoutTemplate: {
        note: 'Separate dev payout after the USDC has landed in Ballet; not part of the Pool borrow sequence. Name the dev address and tranche at signing.',
        to: USDC,
        call: 'transfer(dev, amountUsdc)',
        selector: selectorFor('transfer(address,uint256)'),
        delegateeOrDev: 'NOT_SET',
        dataTemplate: selectorFor('transfer(address,uint256)') + 'DEV_ADDRESS_WORD' + uintWord(drawUsdc),
        exampleAmountUsdc: drawUsdc.toString(),
      },
    },
    provenance: {
      compiler: {
        solc: hashes.solc,
        optimizerRuns: hashes.optimizerRuns,
        evmVersion: hashes.evmVersion,
        forkExecutionEvmVersion: hashes.forkExecutionEvmVersion,
        viaIr: hashes.viaIr,
      },
      deedHashes: hashes.contracts,
      bridgeCreationBytecode: 'deploy/creation-bytecode/EWBAaveDrawdownBridge.hex',
      bridgeCreationBytes: bridge.bytes,
      bridgeCreationSha256: bridge.sha256,
      builder: 'scripts/build-usdc-100k-payload.mjs',
      commitNote: 'hash record and bytecode files are checked by scripts/check-reproducible-build.py and scripts/verify-deed-hashes.py in the deed-hashes workflow; see the commit that wrote this file',
    },
    abiChecks: {
      pool: POOL,
      usdc: USDC,
      weth: WETH,
      variableDebtUsdc: USDC_DEBT,
      collection: EWB_NFT,
      borrowSelector,
      repaySelector,
      setEModeSelector,
      withdrawSelector,
      approveDelegationSelector,
    },
  };
  writeFileSync('deploy/usdc-100k-unsigned-txs.json', JSON.stringify(payload, null, 2) + '\n');
  console.log('wrote deploy/usdc-100k-unsigned-txs.json (100,000 USDC direct drawdown + separate 500,000 USDC template)');
}

main();
