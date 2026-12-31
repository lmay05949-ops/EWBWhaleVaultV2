#!/usr/bin/env node
// Unsigned over-collateralised 510,000 USDC facility through the ERC-6551
// deed stack: the 15-step deed-only sequence, EWBAaveDrawdownBridge deployment
// at nonce 730 with Ballet as the Aave provider (PROVIDER may name a separate
// delegator), the 630 ETH deed face raising the 20 WETH default cap to 315 WETH
// (half the face) on both the authority and the bridge, 800 WETH collateral
// supplied to Aave on behalf of the provider, and three deed-validated
// drawUSDC tranches (10,000 / 100,000 / 400,000 USDC) swapped and settled to
// Ballet. Every draw is checked in-contract for health factor >= 2.0 before
// and after the borrow and the position stays over-collateralised at all times
// (800 WETH collateral, 314.86 WETH borrowed, projected HF 2.134, min 749.67
// WETH at HF 2.0). Signs, deploys and broadcasts nothing. Writes JSON only.
//
// Usage: node scripts/build-usdc-deed-payload.mjs
// Optional env: PROVIDER (the Aave delegator; defaults to Ballet),
// EXPIRY (lockDeedRights expiry, unix seconds; defaults to 2029-03-01),
// DEADLINE (unix seconds for drawUSDC; defaults to 2027-07-01T00:00:00Z).

import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { keccak256 } from '../worker/src/keccak.mjs';
import { selectorFor } from '../worker/src/selectors.mjs';

const BALLET = '0xc82A59594560A3010F336ebe2e9CC4794DCD46cf';
const USDC = '0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48';
const WETH = '0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2';
const WETH_DEBT = '0xeA51d7853EEFb32b6ee06b1C12E6dcCA88Be0fFE';
const POOL = '0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2';
const LIQUIDATION_THRESHOLD_BPS = 8400;
const MIN_HEALTH_FACTOR = 2;
const DEED_FACE_ETH = 630;
const FACILITY_CAP_WETH = 320; // about half the 630 ETH deed face: the face covers the debt ~2:1
const COLLATERAL_WETH = 800;
const ETH_USD_REFERENCE = 1636.04; // live Oracle read at preparation; re-read at signing
const PURPOSE = 'EWB minting-rights deed: unminted rights 761 and 871, 315 ETH each, 630 ETH combined, 730 days';
// Raw USDC base units (6 decimals): 10,000 / 100,000 / 400,000 USDC.
const TRANCHE_USDC_BASE = [10_000_000_000n, 100_000_000_000n, 400_000_000_000n];
// WETH drawn for each tranche, ~2.5% above the reference price: covers the
// 0.05% fee and the roughly 1.3% price impact of selling the stage into the
// 0.05% WETH/USDC pool, so the swap still clears the exact tranche minimum.
const TRANCHE_WETH_WEI = [
  6_270_000_000_000_000_000n,
  62_660_000_000_000_000_000n,
  250_610_000_000_000_000_000n,
];
const DEFAULT_DEADLINE = 1814400000; // 2027-07-01T00:00:00Z
const DEFAULT_EXPIRY = 1867017600; // 2029-03-01 (2027-01-01 reference + 790 days)

const provider = (process.env.PROVIDER || BALLET).toLowerCase();
const providerIsBallet = provider === BALLET.toLowerCase();
const deadline = BigInt(process.env.DEADLINE || DEFAULT_DEADLINE);
const expiry = BigInt(process.env.EXPIRY || DEFAULT_EXPIRY);

function addressWord(address) {
  return '0'.repeat(24) + address.slice(2).toLowerCase();
}

function uintWord(value) {
  return BigInt(value).toString(16).padStart(64, '0');
}

function call(selector, ...words) {
  return selector + words.join('');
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

function lockDeedRightsCalldata(expiresAt) {
  const selector = selectorFor('lockDeedRights(uint256[],string,uint256)');
  const purposeBytes = Buffer.from(PURPOSE, 'utf8');
  const paddedLength = Math.ceil(purposeBytes.length / 32) * 32;
  const purposePadded = Buffer.alloc(paddedLength);
  purposeBytes.copy(purposePadded);
  // head: array offset 0x60, string offset 0xc0, expiresAt
  return (
    selector +
    uintWord(0x60) +
    uintWord(0xc0) +
    uintWord(expiresAt) +
    uintWord(2) +
    uintWord(761) +
    uintWord(871) +
    uintWord(purposeBytes.length) +
    purposePadded.toString('hex')
  );
}

function main() {
  const manifest = JSON.parse(readFileSync('deploy/deed-only-deployment-manifest.json', 'utf8'));
  const deedTxs = JSON.parse(readFileSync('deploy/deed-only-unsigned-txs.json', 'utf8'));
  const predicted = manifest.predictedAtNonce715;
  const bridgeHexText = readFileSync('deploy/creation-bytecode/EWBAaveDrawdownBridge.hex', 'utf8').replace(/\s+/g, '');
  const bridgeHex = bridgeHexText.replace(/^0x/, '');
  if (bridgeHex.length === 0) throw new Error('bridge creation bytecode file is empty');

  const bridgeNonce = 730;
  const bridgeAddress = createAddress(BALLET, bridgeNonce);

  const approveSelector = selectorFor('approve(address,uint256)');
  const supplySelector = selectorFor('supply(address,uint256,address,uint16)');
  const eModeSelector = selectorFor('setUserEMode(uint8)');
  const approveDelegationSelector = selectorFor('approveDelegation(address,uint256)');
  const setRecorderSelector = selectorFor('setRecorder(address)');
  const setFacilityCapSelector = selectorFor('setFacilityCap(uint256)');
  const setLifetimeCapSelector = selectorFor('setLifetimeCap(uint256)');
  const setDrawLimitSelector = selectorFor('setDrawLimit(uint256)');
  const drawUsdcSelector = selectorFor('drawUSDC(uint256,uint256,uint256)');
  if (drawUsdcSelector !== '0x5d263eb8') throw new Error('unexpected drawUSDC selector: ' + drawUsdcSelector);

  const facilityWei = BigInt(FACILITY_CAP_WETH) * 10n ** 18n;
  const collateralWei = BigInt(COLLATERAL_WETH) * 10n ** 18n;
  const totalWeth = TRANCHE_WETH_WEI.reduce((a, b) => a + b, 0n);
  const totalUsdc = TRANCHE_USDC_BASE.reduce((a, b) => a + b, 0n);
  if (totalWeth > facilityWei) throw new Error('draws exceed the facility cap');
  if (facilityWei > BigInt(DEED_FACE_ETH) * 10n ** 18n) throw new Error('cap above the deed face');
  const hfAfterAll = (COLLATERAL_WETH * (LIQUIDATION_THRESHOLD_BPS / 10000)) / (Number(totalWeth) / 1e18);
  if (hfAfterAll < MIN_HEALTH_FACTOR) throw new Error('projected HF below 2.0: ' + hfAfterAll.toFixed(4));
  const minCollateralAtHf2 = ((Number(totalWeth) / 1e18) * MIN_HEALTH_FACTOR) / (LIQUIDATION_THRESHOLD_BPS / 10000);
  const tranches = TRANCHE_USDC_BASE.map((usdc, i) => {
    const weth = TRANCHE_WETH_WEI[i];
    const expectedUsdc = ((Number(weth) / 1e18) * ETH_USD_REFERENCE).toFixed(2);
    const headroomBps = Math.round(
      (((Number(weth) / 1e18) * ETH_USD_REFERENCE * 1e6) / Number(usdc) - 1) * 10000
    );
    if (headroomBps < 50) throw new Error('tranche ' + (i + 1) + ' has under 0.5% price headroom: ' + headroomBps);
    return {
      tranche: i + 1,
      usdcBaseUnits: usdc.toString(),
      usdcDisplay: (Number(usdc) / 1e6).toFixed(6),
      minUsdcOut: usdc.toString(),
      wethWei: weth.toString(),
      wethDisplay: (Number(weth) / 1e18).toFixed(4),
      expectedUsdcAtReference: expectedUsdc,
      priceHeadroomBps: headroomBps,
    };
  });

  const transactions = deedTxs.transactions.map((t) => {
    const tx = { ...t };
    if (tx.step === 12) {
      tx.data = lockDeedRightsCalldata(expiry);
      tx.purpose = PURPOSE;
      tx.expiresAt = expiry.toString();
      tx.returns = '1';
    }
    return tx;
  });
  const add = (tx) => {
    transactions.push(tx);
    return tx;
  };
  let nonce = bridgeNonce;
  let step = 16;

  add({
    step: step++,
    nonce: nonce++,
    from: 'Ballet',
    to: null,
    call: 'CREATE EWBAaveDrawdownBridge(provider, implementation, authority)',
    args: [provider, predicted.implementation, predicted.authority],
    value: '0',
    data: '0x' + bridgeHex + addressWord(provider) + addressWord(predicted.implementation) + addressWord(predicted.authority),
    returns: bridgeAddress,
    note:
      'owner Ballet; fixed 0.05% WETH/USDC SwapRouter route, HF >= 2.0 before and after every draw, settlement exclusively to Ballet; provider is the delegator immutable',
  });
  add({
    step: step++,
    nonce: nonce++,
    from: 'Ballet',
    to: predicted.authority,
    call: 'setRecorder(bridge)',
    value: '0',
    data: call(setRecorderSelector, addressWord(bridgeAddress)),
    note: 'requires provider WETH variable debt == 0; enables recordDraw/recordRepay and the deed-facility cap on draws',
  });
  add({
    step: step++,
    nonce: nonce++,
    from: 'Ballet',
    to: predicted.authority,
    call: 'setFacilityCap(' + FACILITY_CAP_WETH + ' WETH)',
    value: '0',
    data: call(setFacilityCapSelector, uintWord(facilityWei)),
    note: 'raises the shared authority cap from the 20 WETH default to half the 630 ETH deed face; refused after the first recorded draw',
  });
  add({
    step: step++,
    nonce: nonce++,
    from: 'Ballet',
    to: bridgeAddress,
    call: 'setLifetimeCap(' + FACILITY_CAP_WETH + ' WETH)',
    value: '0',
    data: call(setLifetimeCapSelector, uintWord(facilityWei)),
    note: 'same ceiling on the bridge; refused after the first recorded draw',
  });

  const positionSetup = [
    {
      to: WETH,
      call: 'approve(Aave Pool, ' + COLLATERAL_WETH + ' WETH)',
      data: call(approveSelector, addressWord(POOL), uintWord(collateralWei)),
      note: 'bounded allowance equal to the collateral',
    },
    {
      to: POOL,
      call: 'supply(WETH, ' + COLLATERAL_WETH + ' WETH, ' + (providerIsBallet ? 'Ballet' : 'delegator') + ', 0)',
      data: call(supplySelector, addressWord(WETH), uintWord(collateralWei), addressWord(provider), uintWord(0)),
    },
    {
      to: POOL,
      call: 'setUserEMode(0)',
      data: call(eModeSelector, uintWord(0)),
    },
    {
      to: WETH_DEBT,
      call: 'approveDelegation(bridge, ' + FACILITY_CAP_WETH + ' WETH)',
      data: call(approveDelegationSelector, addressWord(bridgeAddress), uintWord(facilityWei)),
      note: 'WETH credit delegation to the bridge on the WETH variable debt token; exact facility cap',
    },
  ];

  if (providerIsBallet) {
    // Ballet is the Aave provider, so the setup calls sit in Ballet's nonce chain.
    for (const tx of positionSetup) {
      add({
        step: step++,
        nonce: nonce++,
        from: 'Ballet',
        to: tx.to,
        call: tx.call,
        value: '0',
        data: tx.data,
        note: tx.note || 'Aave position setup for the delegator account before any drawUSDC',
      });
    }
  }

  let cumulativeWei = 0n;
  const draws = [];
  for (let i = 0; i < TRANCHE_WETH_WEI.length; i++) {
    const usdc = TRANCHE_USDC_BASE[i];
    const weth = TRANCHE_WETH_WEI[i];
    cumulativeWei += weth;
    const limitStep = step++;
    const limitNonce = nonce++;
    add({
      step: limitStep,
      nonce: limitNonce,
      from: 'Ballet',
      to: bridgeAddress,
      call: 'setDrawLimit(' + (Number(cumulativeWei) / 1e18).toFixed(2) + ' WETH)',
      value: '0',
      data: call(setDrawLimitSelector, uintWord(cumulativeWei)),
      note: 'stage ' + (i + 1) + ' draw limit: cumulative drawn WETH may not pass this total',
    });
    const drawStep = step++;
    const drawNonce = nonce++;
    add({
      step: drawStep,
      nonce: drawNonce,
      from: 'Ballet',
      to: bridgeAddress,
      call:
        'drawUSDC(' +
        (Number(weth) / 1e18).toFixed(2) +
        ' WETH, ' +
        usdc.toString() +
        ' USDC min, deadline ' +
        deadline.toString() +
        ')',
      value: '0',
      data: call(drawUsdcSelector, uintWord(weth), uintWord(usdc), uintWord(deadline)),
      requiresAuthorization: i === 0 ? 'first tranche only' : 'fresh authorization after the prior stage is verified',
      note:
        'borrows ' +
        (Number(weth) / 1e18).toFixed(2) +
        ' WETH on behalf of the provider, swaps on the fixed 0.05% WETH/USDC pool with minimum out ' +
        usdc.toString() +
        ', settles all USDC to Ballet; reverts atomically on HF < 2.0, slippage or expiry',
    });
    draws.push({
      stage: i + 1,
      limitStep,
      limitNonce,
      drawStep,
      drawNonce,
      usdcBaseUnits: usdc.toString(),
      minUsdcOut: usdc.toString(),
      wethWei: weth.toString(),
      wethDisplay: (Number(weth) / 1e18).toFixed(4),
      cumulativeDrawnWeth: (Number(cumulativeWei) / 1e18).toFixed(4),
      projectedHealthFactorAfter: (
        (COLLATERAL_WETH * (LIQUIDATION_THRESHOLD_BPS / 10000)) /
        (Number(cumulativeWei) / 1e18)
      ).toFixed(4),
    });
  }

  const payload = {
    schema: 'ewb-usdc-deed-overcollateralised-unsigned-transactions/v1',
    status: 'READY_FOR_ETHERSCAN_SIGNING',
    financialStatus: 'HOLD_ACTIVE',
    signingEnabled: false,
    broadcastEnabled: false,
    authorizedBorrowingWeth: '0',
    authorizedBorrowingUsdc: '0',
    chainId: 1,
    sender: BALLET,
    settlementBeneficiary: BALLET,
    collateralProvider: provider,
    collateralProviderIsBallet: providerIsBallet,
    signingMode:
      'ETHERSCAN_ONLY: Ballet signs every transaction in sequence (the delegator setup calls too when Ballet is the provider); no private key in repo.',
    overCollateralisationPolicy: {
      rule: 'over-collateralised at all times',
      collateralWeth: COLLATERAL_WETH.toString(),
      maxDebtWeth: (Number(totalWeth) / 1e18).toFixed(4),
      projectedHealthFactor: hfAfterAll.toFixed(4),
      minCollateralWethAtHf2: minCollateralAtHf2.toFixed(4),
      collateralBufferWethAtHf2: (COLLATERAL_WETH - minCollateralAtHf2).toFixed(4),
      liquidationThresholdBps: LIQUIDATION_THRESHOLD_BPS,
      deedFaceEth: DEED_FACE_ETH,
      facilityCapWeth: FACILITY_CAP_WETH,
      note:
        'Collateral and debt are both WETH, so the health factor does not move with the ETH/USD price. The bridge enforces HF >= 2.0 before and after every draw, and the ' +
        FACILITY_CAP_WETH +
        ' WETH cap is about half the 630 ETH deed face: the deed face covers the whole debt ~2:1.',
    },
    terms: {
      asset: 'USDC ' + USDC,
      borrowedAsset: 'WETH ' + WETH,
      interestRateMode: 2,
      referralCode: 0,
      onBehalfOf: provider,
      eMode: 0,
      termDays: 730,
      minimumHealthFactor: '2.0',
      totalUsdcBaseUnits: totalUsdc.toString(),
      totalUsdcDisplay: (Number(totalUsdc) / 1e6).toFixed(6),
      totalWethWei: totalWeth.toString(),
      totalWethDisplay: (Number(totalWeth) / 1e18).toFixed(4),
      deedLockExpiresAt: expiry.toString(),
      deadline: deadline.toString(),
      tranches,
      collateralSource:
        'the provider must hold ' +
        COLLATERAL_WETH +
        ' WETH before signing; the deed face (630 ETH) is never Aave collateral',
    },
    providerPositionSetup: providerIsBallet ? [] : positionSetup.map((tx) => ({ ...tx, sentBy: 'delegator' })),
    executionOrder: providerIsBallet
      ? '1-15 deed stack, 16 wrapper CREATE (provider Ballet), 17 setRecorder, 18-19 facility caps, 20-23 Ballet Aave setup (approve, supply 800 WETH, E-Mode 0, approveDelegation 315 WETH), then each stage: setDrawLimit followed by drawUSDC. Verify after every stage before the next.'
      : '1-15 deed stack (Ballet), 16 wrapper CREATE, 17 setRecorder, 18-19 facility caps, delegator setup before the first draw, then each stage: setDrawLimit followed by drawUSDC. Verify after every stage before the next.',
    verificationAfterEachStage: [
      'Ballet USDC balance increased by at least the stage minUsdcOut',
      'authority.drawnWeth() and bridge.drawnWeth() equal the cumulative WETH drawn',
      'provider Aave health factor >= 2.0 (projected ' + hfAfterAll.toFixed(4) + ' after all three stages)',
      'USDC reserve active, unfrozen and not paused with liquidity >= the stage minimum',
      'latest round data on the fixed 0.05% WETH/USDC pool shows depth for the next stage before signing it',
    ],
    preSignGates: [
      providerIsBallet
        ? 'provider set to Ballet ' + BALLET + ' (Ballet signs the setup calls in sequence); rebuild with PROVIDER=0x... for a separate delegator'
        : 'provider set to ' + provider + ' (separate delegator: its four setup calls must be signed and confirmed before the first drawUSDC)',
      're-read Ballet pending nonce at signing; predicted addresses assume nonce 715',
      'provider holds ' + COLLATERAL_WETH + ' WETH before step ' + (providerIsBallet ? '20' : '21'),
      'provider WETH borrowAllowance(provider, bridge) >= ' + FACILITY_CAP_WETH + ' WETH before the first drawUSDC',
      'deed lock expiry ' + expiry.toString() + ' and draw deadline ' + deadline.toString() + ' must be in the future; rebuild with EXPIRY / DEADLINE if not',
      'decode each Etherscan prompt: target, selector, WETH amount, USDC minimum, deadline or limit',
    ],
    predicted: {
      implementation: predicted.implementation,
      vault: predicted.vault,
      authority: predicted.authority,
      account761: predicted.account761,
      account871: predicted.account871,
      bridge: bridgeAddress,
      bridgeCreationBytes: bridgeHex.length / 2,
      bridgeCreationSha256: createHash('sha256').update(Buffer.from(bridgeHex, 'hex')).digest('hex'),
      bridgeCreationBytecodeFile: 'deploy/creation-bytecode/EWBAaveDrawdownBridge.hex',
    },
    nonceAtPreparation: 715,
    warning:
      'Nonces assume Ballet pending nonce 715 and every earlier step included in order. The draw steps are borrowing and require owner authorization before signing; re-read the pending nonce at signing. Nothing here is signed or broadcast.',
    transactions,
    draws,
    abiChecks: {
      pool: POOL,
      weth: WETH,
      usdc: USDC,
      wethDebt: WETH_DEBT,
      drawUsdcSelector,
      setFacilityCapSelector,
      setLifetimeCapSelector,
      setDrawLimitSelector,
    },
  };
  writeFileSync('deploy/usdc-deed-unsigned-txs.json', JSON.stringify(payload, null, 2) + '\n');

  // Split: infrastructure only (no collateral, no borrowing) and drawdown only.
  const infra = transactions.filter((t) => t.step <= 19);
  const drawdown = transactions.filter((t) => t.step >= 20);
  writeFileSync(
    'deploy/wrapper-infra-unsigned-txs.json',
    JSON.stringify(
      {
        schema: 'ewb-wrapper-infrastructure-unsigned-transactions/v1',
        status: 'UNSIGNED_INFRASTRUCTURE_ONLY',
        financialStatus: 'HOLD_ACTIVE',
        chainId: 1,
        sender: BALLET,
        note: 'Deployment and wiring only: contract creation, ERC-6551 accounts, deed binding, recorder and caps. No collateral is transferred and nothing is borrowed.',
        predicted: payload.predicted,
        transactions: infra,
        abiChecks: payload.abiChecks,
      },
      null,
      2
    ) + '\n'
  );
  writeFileSync(
    'deploy/wrapper-drawdown-unsigned-txs.json',
    JSON.stringify(
      {
        schema: 'ewb-wrapper-drawdown-unsigned-transactions/v1',
        status: 'UNSIGNED_DRAWDOWN_ONLY',
        financialStatus: 'HOLD_ACTIVE',
        chainId: 1,
        sender: BALLET,
        note: 'Financial operations only: collateral supply, delegation, draw limits and drawUSDC. Sign only with separate financial authorization; requires the infrastructure already deployed and funded collateral.',
        overCollateralisationPolicy: payload.overCollateralisationPolicy,
        terms: payload.terms,
        draws: payload.draws,
        transactions: drawdown,
      },
      null,
      2
    ) + '\n'
  );

  // Raw first transaction (CREATE EWBUnmintedDeedAccount) ready for Ballet to sign.
  const first = transactions[0];
  writeFileSync(
    'deploy/first-tx-raw.json',
    JSON.stringify(
      {
        schema: 'ewb-first-deployment-transaction-raw/v1',
        chainId: 1,
        from: BALLET,
        to: null,
        nonce: first.nonce,
        value: '0x0',
        gas: '0x16e360',
        data: first.data,
        creationBytecodeBytes: (first.data.length - 2) / 2,
        predictedContractAddress: first.returns,
        note: 'Raw CREATE fields: data includes the constructor (none) and creation bytecode. Set EIP-1559 maxFeePerGas/maxPriorityFeePerGas in Ballet wallet at signing (suggest maxFee 0.5 gwei, priority 0.01 gwei), sign with chainId 1 and broadcast the signed raw transaction on https://etherscan.io/pushTx.',
      },
      null,
      2
    ) + '\n'
  );
  console.log('bridge predicted at nonce ' + bridgeNonce + ': ' + bridgeAddress);
  console.log('wrote deploy/usdc-deed-unsigned-txs.json (' + transactions.length + ' Ballet transactions, provider ' + provider + ')');
}

main();
