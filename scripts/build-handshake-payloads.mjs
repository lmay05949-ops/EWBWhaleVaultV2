#!/usr/bin/env node
// Unsigned payloads for the EWB deed-credit handshake routes. Builds two JSON
// files from the current sources and the committed bytecode, with the exact
// constructor arguments, calldata and EIP-712 agreement digests:
//
//   1. deploy/handshake-usdc-unsigned-txs.json — the packaged USDC handshake
//      (deed-credit-handshake/contracts/EWBDeedCreditHandshake.sol): 20,000
//      USDC non-revolving facility, 10,000 USDC first draw, WhaleVault V1
//      hardcoded as WHALE.
//   2. deploy/handshake-weth-unsigned-txs.json — the current WETH handshake
//      (contracts/EWBDeedCreditHandshake.sol): 20 WETH facility chained onto
//      the 15-step deed-only stack and EWBMintingRightsAuthority.
//
// Signs, deploys and broadcasts nothing. Owner-supplied document hashes,
// expiry and deadline are placeholders and are flagged as such.
//
// Optional env: EXPIRY, DEADLINE (unix seconds).

import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { keccak256 } from '../worker/src/keccak.mjs';
import { selectorFor } from '../worker/src/selectors.mjs';

const BALLET = '0xc82A59594560A3010F336ebe2e9CC4794DCD46cf';
const V1 = '0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529';
const NFT = '0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4';
const USDC = '0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48';
const USDC_DEBT = '0x72E95b8931767C79bA4EeE721354d6E99a61D004';
const WETH = '0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2';
const WETH_DEBT = '0xeA51d7853EEFb32b6ee06b1C12E6dcCA88Be0fFE';
const POOL = '0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2';
const ORACLE = '0x5a82a37899219f58cBd21D7F1873554eb5A21bEe';
const V1_CODEHASH = '0x707a799d742699c8cc9de97dbeef46d02638919c3407b73f2a880c961fbf0e27';
const NFT_CODEHASH = '0xacb480097f75fa7290e6eef4227fa551055523d36b968ae5a62a5b844e02fae0';
const BALLET_NONCE = 715;
const USDC_FACILITY_CAP = 20_000n * 10n ** 6n;
const USDC_INITIAL_DRAW = 10_000n * 10n ** 6n;
const WETH_FACILITY_CAP = 20n * 10n ** 18n;
const WETH_INITIAL_DRAW = 20n * 10n ** 18n;
const DEFAULT_EXPIRY = 1867017600; // 2027-01-01 reference + 790 days
const DEFAULT_DEADLINE = 1801353600; // 2027-01-01 reference + 30 days
const LIVE_BLOCK = 26749940;
const WETH_PRICE_USD = 1639.89;
const USDC_PRICE_USD = 0.999811;
const LT_BPS = 8400;

const expiry = BigInt(process.env.EXPIRY || DEFAULT_EXPIRY);
const deadline = BigInt(process.env.DEADLINE || DEFAULT_DEADLINE);

function addrWord(address) {
  return address.replace(/^0x/, '').toLowerCase().padStart(64, '0');
}

function uintWord(value) {
  return BigInt(value).toString(16).padStart(64, '0');
}

function bytes32Word(hex) {
  const clean = hex.replace(/^0x/, '').toLowerCase();
  if (clean.length !== 64) throw new Error('not a 32-byte value: ' + hex);
  return clean;
}

function call(selector, ...words) {
  return selector + words.join('');
}

function keccakHex(input) {
  return '0x' + Buffer.from(keccak256(input)).toString('hex');
}

function keccakBuf(...buffers) {
  return Buffer.from(keccak256(new Uint8Array(Buffer.concat(buffers))));
}

function wordBuffer(value) {
  return Buffer.from(uintWord(value), 'hex');
}

function addressBuffer(address) {
  return Buffer.from(addrWord(address), 'hex');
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

function readHex(file) {
  const text = readFileSync(file, 'utf8').replace(/\s+/g, '');
  if (!text.startsWith('0x')) throw new Error('not 0x hex: ' + file);
  const bytes = Buffer.from(text.replace(/^0x/, ''), 'hex');
  return { hex: bytes.toString('hex'), bytes };
}

function artifactInfo(name) {
  const creation = readHex('deploy/creation-bytecode/' + name + '.hex');
  const runtime = readHex('deploy/runtime-bytecode/' + name + '.hex');
  return {
    name,
    creationHex: creation.hex,
    creationBytes: creation.bytes.length,
    creationSha256: createHash('sha256').update(creation.bytes).digest('hex'),
    runtimeTemplateBytes: runtime.bytes.length,
    runtimeTemplateSha256: createHash('sha256').update(runtime.bytes).digest('hex'),
  };
}

/// @dev keccak256 of a deployed vault runtime: the template from
///      deploy/runtime-bytecode with its constructor immutable (oracle) filled.
function deployedCodehash(name, immutableWord) {
  const runtime = readHex('deploy/runtime-bytecode/' + name + '.hex');
  const hashes = JSON.parse(readFileSync('deploy/deed-runtime-hashes.json', 'utf8'));
  const ranges = hashes.contracts[name].immutableReferences;
  for (const [start, length] of ranges) {
    if (length !== 32) throw new Error('unexpected immutable length for ' + name);
    immutableWord.copy(runtime.bytes, start);
  }
  return '0x' + Buffer.from(keccak256(new Uint8Array(runtime.bytes))).toString('hex');
}

function agreementDigest(verifyingContract, facilityCap, initialDraw, a) {
  const domainTypehash = Buffer.from(
    keccak256(new TextEncoder().encode('EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)'))
  );
  const nameHash = Buffer.from(keccak256(new TextEncoder().encode('EWB Private Credit Agreement')));
  const versionHash = Buffer.from(keccak256(new TextEncoder().encode('1')));
  const domainSeparator = keccakBuf(
    domainTypehash,
    nameHash,
    versionHash,
    wordBuffer(1n),
    addressBuffer(verifyingContract)
  );
  const agreementTypehash = Buffer.from(
    keccak256(
      new TextEncoder().encode(
        'PrivateCreditAgreement(address provider,address beneficiary,uint256 facilityCap,uint256 initialDraw,bytes32 deedHash,bytes32 evidenceHash,bytes32 termsHash,uint256 lockId,uint256 expiresAt,uint256 acceptanceDeadline)'
      )
    )
  );
  const structHash = keccakBuf(
    agreementTypehash,
    addressBuffer(BALLET),
    addressBuffer(BALLET),
    wordBuffer(facilityCap),
    wordBuffer(initialDraw),
    Buffer.from(bytes32Word(a.deed), 'hex'),
    Buffer.from(bytes32Word(a.evidence), 'hex'),
    Buffer.from(bytes32Word(a.terms), 'hex'),
    wordBuffer(a.lockId),
    wordBuffer(a.expiry),
    wordBuffer(a.deadline)
  );
  const digest = keccakBuf(Buffer.from([0x19, 0x01]), domainSeparator, structHash);
  return {
    domainSeparator: '0x' + domainSeparator.toString('hex'),
    agreementDigest: '0x' + digest.toString('hex'),
  };
}

function main() {
  const bindSelector = selectorFor('bindAndDrawAsBallet((bytes32,bytes32,bytes32,uint256,uint256,uint256))');
  if (bindSelector !== '0xc0f7bc13') throw new Error('unexpected bindAndDrawAsBallet selector: ' + bindSelector);
  const delegationSelector = selectorFor('approveDelegation(address,uint256)');
  if (delegationSelector !== '0xc04a8a10') throw new Error('unexpected approveDelegation selector: ' + delegationSelector);
  const setRecorderSelector = selectorFor('setRecorder(address)');

  const manifest = JSON.parse(readFileSync('deploy/deed-only-deployment-manifest.json', 'utf8'));
  const deedTxs = JSON.parse(readFileSync('deploy/deed-only-unsigned-txs.json', 'utf8'));
  const predictedStack = manifest.predictedAtNonce715;
  const compileRecord = JSON.parse(readFileSync('deploy/handshake-artifacts.json', 'utf8'));

  // Owner-supplied document commitments: placeholders until the deed is signed.
  const agreementTemplate = {
    deed: keccakHex('REPLACE_WITH_SIGNED_DEED_HASH'),
    evidence: keccakHex('REPLACE_WITH_EVIDENCE_HASH'),
    terms: keccakHex('REPLACE_WITH_TERMS_HASH'),
    lockId: 1,
    expiry: expiry.toString(),
    deadline: deadline.toString(),
    placeholderHashes: true,
  };

  const minCollateralUsdc = ((2 * 10_000) / (WETH_PRICE_USD * (LT_BPS / 10000))).toFixed(4);
  const minCollateralWeth = ((2 * 20) / (LT_BPS / 10000)).toFixed(4);

  // ---------------------------------------------------------------------
  // 1. Packaged USDC handshake (deed-credit-handshake/contracts)
  // ---------------------------------------------------------------------
  const usdcArtifact = artifactInfo('EWBDeedCreditHandshakeUsdc');
  const usdcWrapper = createAddress(BALLET, BALLET_NONCE);
  const usdcAgreement = agreementDigest(usdcWrapper, USDC_FACILITY_CAP, USDC_INITIAL_DRAW, agreementTemplate);
  const usdcCreateData =
    '0x' +
    usdcArtifact.creationHex +
    addrWord(BALLET) +
    bytes32Word(V1_CODEHASH) +
    bytes32Word(NFT_CODEHASH);
  const usdcBindData = call(
    bindSelector,
    bytes32Word(agreementTemplate.deed),
    bytes32Word(agreementTemplate.evidence),
    bytes32Word(agreementTemplate.terms),
    uintWord(agreementTemplate.lockId),
    uintWord(agreementTemplate.expiry),
    uintWord(agreementTemplate.deadline)
  );

  const usdcPayload = {
    schema: 'ewb-handshake-usdc-unsigned-transactions/v1',
    status: 'UNSIGNED_TEMPLATE_BLOCKED_ON_V1_LOCK',
    financialStatus: 'HOLD_ACTIVE',
    signingEnabled: false,
    broadcastEnabled: false,
    route:
      'Packaged USDC deed credit handshake (deed-credit-handshake/contracts/EWBDeedCreditHandshake.sol): 20,000 USDC non-revolving facility, 10,000 USDC first draw, Ballet is debtor, delegator and beneficiary',
    sender: BALLET,
    beneficiary: BALLET,
    collateralProvider: BALLET,
    preparedAtBlock: LIVE_BLOCK,
    compiler: compileRecord.compiler,
    wrapper: {
      artifact: 'deploy/creation-bytecode/EWBDeedCreditHandshakeUsdc.hex',
      creationBytes: usdcArtifact.creationBytes,
      creationSha256: usdcArtifact.creationSha256,
      runtimeTemplateBytes: usdcArtifact.runtimeTemplateBytes,
      runtimeTemplateSha256: usdcArtifact.runtimeTemplateSha256,
      compiledNote: compileRecord.note,
    },
    constructorArguments: {
      provider_: BALLET,
      whaleHash_: V1_CODEHASH,
      nftHash_: NFT_CODEHASH,
    },
    terms: {
      whale: 'WhaleVault V1 ' + V1 + ' (hardcoded constant in the source)',
      nft: NFT,
      usdc: USDC,
      usdcVariableDebt: USDC_DEBT,
      aavePool: POOL,
      oracle: ORACLE,
      facilityCapUsdcBaseUnits: USDC_FACILITY_CAP.toString(),
      initialDrawUsdcBaseUnits: USDC_INITIAL_DRAW.toString(),
      facilityCapUsdc: '20000',
      initialDrawUsdc: '10000',
      interestRateMode: 2,
      minHealthFactor: '2.0',
      termDays: 730,
      faceEth: '630',
      rights: [761, 871],
      rightsTier: '0 (Epic)',
      entrypoint: 'bindAndDrawAsBallet((bytes32,bytes32,bytes32,uint256,uint256,uint256))',
      entrypointSelector: bindSelector,
    },
    predicted: {
      wrapper: usdcWrapper,
      wrapperNonce: BALLET_NONCE,
      balletPendingNonce: BALLET_NONCE,
      note: 'CREATE from Ballet nonce 715; re-read the pending nonce before signing, a different nonce changes the address and the EIP-712 domain.',
    },
    agreement: {
      ...agreementTemplate,
      ...usdcAgreement,
      note: 'Digest for the placeholder hashes above and the predicted wrapper as verifyingContract. After deployment read commitment() / agreementDigest() on the wrapper; replace the three hashes, expiry and deadline before signing.',
    },
    transactions: [
      {
        step: 1,
        nonce: BALLET_NONCE,
        from: 'Ballet',
        to: null,
        call: 'CREATE EWBDeedCreditHandshake(provider_=Ballet, whaleHash_=WhaleVault V1 codehash, nftHash_=collection codehash)',
        args: [BALLET, V1_CODEHASH, NFT_CODEHASH],
        value: '0',
        data: usdcCreateData,
        returns: usdcWrapper,
        note: 'constructor checks chainid 1, V1/NFT codehashes, V1 owner == Ballet, V1 not paused, USDC debt token POOL/underlying and the oracle; any mismatch reverts Configuration()',
      },
      {
        step: 2,
        nonce: BALLET_NONCE + 1,
        from: 'Ballet',
        to: USDC_DEBT,
        call: 'approveDelegation(wrapper, 10000000000)',
        value: '0',
        data: call(delegationSelector, addrWord(usdcWrapper), uintWord(USDC_INITIAL_DRAW)),
        note: 'exact 10,000 USDC delegation on the variable debt token; Ballet mode requires allowance == tranche and consumes it to zero',
      },
      {
        step: 3,
        nonce: BALLET_NONCE + 2,
        from: 'Ballet',
        to: usdcWrapper,
        call: 'bindAndDrawAsBallet((deed, evidence, terms, 1, expiry, deadline))',
        selector: bindSelector,
        value: '0',
        data: usdcBindData,
        note: 'binds the deed commitments, accepts as Ballet, borrows 10,000 USDC variable mode 2 onBehalfOf Ballet and forwards the USDC to Ballet atomically; reverts until the V1 lock and the Aave collateral gate exist',
      },
    ],
    prerequisiteGates: [
      'WhaleVault V1 lock over rights 761 and 871: tier 0 assigned, isMintingRightLocked true, tokenIdToLockId == idOfLock, getLock(1) active, face 630 ETH, lockExpiry >= expiry (BLOCKER below)',
      'Both rights still unminted (ownerOf(761) and ownerOf(871) revert with the collection nonexistent-token error)',
      'EWBGorillaOracle 0x5a82...1bEe getFloorPriceETH() fresh and <= 315 ETH, getETHUSDPrice() > 0',
      'Ballet Aave account: collateral > 0, HF >= 2.0 before and after, available borrows >= 10,000 USDC, projected HF >= 2.0; needs at least ' +
        minCollateralUsdc +
        ' WETH at $' +
        WETH_PRICE_USD +
        ' and 84% LT for exactly HF 2.0 (Ballet has 0 collateral today)',
      'Existing Ballet -> Ballet 10,000 USDC delegation does not cover the wrapper; step 2 names the wrapper',
    ],
    blockers: [
      'WhaleVault V1 0x7048...07529 cannot tier or lock rights 761/871: lockCount() 0, tokenTiers(761)/(871) = (0, false), tiersLocked() true. Read at block 26,749,940: setTokenTiers([761,871],[0,0]) from Ballet reverts "Tiers permanently locked"; lockMintingRights([761,871], purpose, expiry) from Ballet reverts TierNotAssigned(761) (0x7acb76dc, arg 761). The packaged handshake hardcodes WHALE = V1, so its _security() check cannot pass on live state until a lock record exists over 761/871.',
      'Oracle floor is 4.29 ETH and fresh at block 26,749,902 (manualFloorMaxAge 604,800 s); it must still be fresh when bindAndDrawAsBallet is sent.',
      'Ballet holds 0 WETH and 0 Aave collateral (collateral 0, debt 0, HF max) and has no WETH provider; the handshake supplies no collateral.',
      'Ballet pending nonce 715 at block 26,749,902; re-read before signing.',
      'Not enforced lending on V1: WhaleVault V1 unlockMintingRights is owner-only with no debt check and the handshake has no remaining balance read, so the lock can be unlocked by the owner while the loan stands, and the handshake has no default or seizure function. Use the authority-gated stack (handshake-weth-unsigned-txs.json) where release and unlock wait for repayment.',
    ],
    abiChecks: {
      bindAndDrawAsBalletSelector: bindSelector,
      approveDelegationSelector: delegationSelector,
      usdcDebt: USDC_DEBT,
      usdc: USDC,
      whaleV1: V1,
    },
    warning:
      'Unsigned template. Nothing here is signed, deployed or broadcast. The three document hashes, expiry and deadline are placeholders and the V1 lock gate is currently open only as a blocker (see blockers).',
  };
  writeFileSync('deploy/handshake-usdc-unsigned-txs.json', JSON.stringify(usdcPayload, null, 2) + '\n');

  // ---------------------------------------------------------------------
  // 2. Current WETH handshake (contracts/EWBDeedCreditHandshake.sol) on the
  //    deed-only stack, as backup
  // ---------------------------------------------------------------------
  const wethArtifact = artifactInfo('EWBHandshakeWeth');
  const wethHandshakeNonce = BALLET_NONCE + 15; // after the 15-step deed-only stack
  const wethHandshake = createAddress(BALLET, wethHandshakeNonce);
  const oracleWord = Buffer.from(addrWord(ORACLE), 'hex');
  const vaultCodehash = deployedCodehash('EWBUnmintedRightsVault', oracleWord);
  const wethAgreement = agreementDigest(wethHandshake, WETH_FACILITY_CAP, WETH_INITIAL_DRAW, agreementTemplate);
  const wethCreateData =
    '0x' +
    wethArtifact.creationHex +
    addrWord(BALLET) +
    addrWord(predictedStack.authority) +
    bytes32Word(vaultCodehash) +
    bytes32Word(NFT_CODEHASH);

  const transactions = deedTxs.transactions.map((t) => ({ ...t }));
  const add = (tx) => {
    transactions.push(tx);
    return tx;
  };
  add({
    step: 16,
    nonce: wethHandshakeNonce,
    from: 'Ballet',
    to: null,
    call: 'CREATE EWBDeedCreditHandshake(provider_=Ballet, authority_=predicted authority, whaleHash_=EWBUnmintedRightsVault codehash, nftHash_=collection codehash)',
    args: [BALLET, predictedStack.authority, vaultCodehash, NFT_CODEHASH],
    value: '0',
    data: wethCreateData,
    returns: wethHandshake,
    note: 'WHALE is read from authority.vault() = the predicted EWBUnmintedRightsVault; constructor also checks V1-style owner/paused on that vault (BLOCKER below)',
  });
  add({
    step: 17,
    nonce: wethHandshakeNonce + 1,
    from: 'Ballet',
    to: predictedStack.authority,
    call: 'setRecorder(handshake)',
    value: '0',
    data: call(setRecorderSelector, addrWord(wethHandshake)),
    note: 'one-time recorder; requires provider WETH debt 0 and handshake.authority() == authority',
  });
  add({
    step: 18,
    nonce: wethHandshakeNonce + 2,
    from: 'Ballet',
    to: WETH_DEBT,
    call: 'approveDelegation(handshake, 20 WETH)',
    value: '0',
    data: call(delegationSelector, addrWord(wethHandshake), uintWord(WETH_INITIAL_DRAW)),
    note: 'exact 20 WETH delegation on the WETH variable debt token; Ballet mode requires allowance == tranche',
  });
  add({
    step: 19,
    nonce: wethHandshakeNonce + 3,
    from: 'Ballet',
    to: wethHandshake,
    call: 'bindAndDrawAsBallet((deed, evidence, terms, 1, expiry, deadline))',
    selector: bindSelector,
    value: '0',
    data: call(
      bindSelector,
      bytes32Word(agreementTemplate.deed),
      bytes32Word(agreementTemplate.evidence),
      bytes32Word(agreementTemplate.terms),
      uintWord(agreementTemplate.lockId),
      uintWord(agreementTemplate.expiry),
      uintWord(agreementTemplate.deadline)
    ),
    note: 'requires the provider (Ballet) to hold Aave collateral for HF >= 2.0 on the 20 WETH borrow and the collateral supply below before this step',
  });

  const wethPayload = {
    schema: 'ewb-handshake-weth-unsigned-transactions/v1',
    status: 'UNSIGNED_TEMPLATE_READY_FOR_DEPLOYMENT',
    financialStatus: 'HOLD_ACTIVE',
    signingEnabled: false,
    broadcastEnabled: false,
    route:
      'Current WETH deed credit handshake (contracts/EWBDeedCreditHandshake.sol): 20 WETH facility on the 15-step deed-only stack, Ballet as provider and beneficiary',
    sender: BALLET,
    beneficiary: BALLET,
    collateralProvider: BALLET,
    preparedAtBlock: LIVE_BLOCK,
    compiler: compileRecord.compiler,
    handshake: {
      artifact: 'deploy/creation-bytecode/EWBHandshakeWeth.hex',
      creationBytes: wethArtifact.creationBytes,
      creationSha256: wethArtifact.creationSha256,
      runtimeTemplateBytes: wethArtifact.runtimeTemplateBytes,
      runtimeTemplateSha256: wethArtifact.runtimeTemplateSha256,
    },
    constructorArguments: {
      provider_: BALLET,
      authority_: predictedStack.authority,
      whaleHash_: vaultCodehash,
      nftHash_: NFT_CODEHASH,
    },
    terms: {
      authority: predictedStack.authority,
      vault: predictedStack.vault,
      vaultCodehash: vaultCodehash,
      weth: WETH,
      wethVariableDebt: WETH_DEBT,
      aavePool: POOL,
      oracle: ORACLE,
      facilityCapWethWei: WETH_FACILITY_CAP.toString(),
      initialDrawWethWei: WETH_INITIAL_DRAW.toString(),
      interestRateMode: 2,
      minHealthFactor: '2.0',
      termDays: 730,
      faceEth: '630',
      rights: [761, 871],
      entrypoint: 'bindAndDrawAsBallet((bytes32,bytes32,bytes32,uint256,uint256,uint256))',
      entrypointSelector: bindSelector,
      deedLtvBps: 5000,
      underwriting:
        'draw <= 50% of the authority recorded stated deed value (630 ETH face -> 315 ETH), read live in _credit; zero deed value fails closed',
      enforcement:
        'the handshake is the authority recorder and answers outstandingByLock(lockId) with the provider WETH debt, so authority.release() and the vault unlock fail closed until the loan is repaid; the handshake has no default or seizure function, so liquidation stays the EWBCreditBridge / ERC-6551 lien route',
    },
    predicted: {
      handshake: wethHandshake,
      handshakeNonce: wethHandshakeNonce,
      balletPendingNonce: BALLET_NONCE,
      deedStack: predictedStack,
      note: 'Nonces assume Ballet pending nonce 715 and steps 1-15 included in order; step 16 is CREATE at nonce 730.',
    },
    agreement: {
      ...agreementTemplate,
      ...wethAgreement,
      note: 'Digest for the placeholder hashes above and the predicted handshake as verifyingContract; recompute after deployment from commitment() / agreementDigest().',
    },
    transactions,
    collateralSupply: {
      note:
        'The WETH handshake borrows WETH on behalf of the provider (Ballet) and checks collateral > 0, HF >= 2.0 before and a projected and post-borrow HF >= 2.0. It supplies no collateral itself. A WETH holder must supply on behalf of Ballet before step 19: at 84% WETH liquidation threshold, 20 WETH debt needs at least ' +
        minCollateralWeth +
        ' WETH collateral for exactly HF 2.0 (this is independent of the ETH/USD price because collateral and debt are both WETH).',
      transactions: [
        {
          from: 'WETH holder',
          to: WETH,
          call: 'approve(Aave Pool, collateralWeth)',
          note: 'bounded allowance equal to the collateral supplied',
        },
        {
          from: 'WETH holder',
          to: POOL,
          call: 'supply(WETH, collateralWeth, Ballet, 0)',
          note: 'onBehalfOf = Ballet so the aWETH belongs to Ballet Aave account',
        },
        {
          from: 'WETH holder',
          to: POOL,
          call: 'setUserEMode(0)',
          note: 'Ballet account must be in E-Mode 0',
        },
      ],
    },
    prerequisiteGates: [
      'The 15-step deed-only stack (steps 1-15) deployed and bound: authority ' + predictedStack.authority + ', vault ' + predictedStack.vault,
      'WETH handshake constructor needs WHALE (= authority.vault() = EWBUnmintedRightsVault) to expose owner(), paused(), tokenTiers(), lockMintingRights state, isMintingRightLocked(), tokenIdToLockId() and getLock() (BLOCKER below)',
      'Ballet Aave account holds >= ' + minCollateralWeth + ' WETH collateral (HF exactly 2.0 for the 20 WETH borrow; higher for a buffer) before step 19',
      'Ballet approveDelegation(handshake, 20 WETH) on the WETH variable debt token is exact (Ballet mode)',
      'EWBGorillaOracle floor fresh and <= 315 ETH at bind',
    ],
    blockers: [
      'Authority and vault are not deployed yet; steps 1-15 deploy and bind them.',
      'Ballet holds 0 WETH (balance checked at block 26,749,940: ~0.019 ETH native, 0 WETH); a WETH holder must supply collateral on Ballet behalf.',
      'No default or seizure function exists in the handshake: the loan is enforced by the recorder release gate (deed stays locked until repaid) but liquidation is the EWBCreditBridge / ERC-6551 lien route, not this contract.',
    ],
    abiChecks: {
      bindAndDrawAsBalletSelector: bindSelector,
      approveDelegationSelector: delegationSelector,
      setRecorderSelector,
      wethDebt: WETH_DEBT,
      weth: WETH,
    },
    warning:
      'Unsigned template and backup route. Nothing here is signed, deployed or broadcast. The document hashes, expiry and deadline are placeholders; the constructor currently reverts against EWBUnmintedRightsVault (see blockers).',
  };
  writeFileSync('deploy/handshake-weth-unsigned-txs.json', JSON.stringify(wethPayload, null, 2) + '\n');

  console.log('USDC handshake predicted at nonce ' + BALLET_NONCE + ': ' + usdcWrapper + ' (' + usdcPayload.status + ')');
  console.log('WETH handshake predicted at nonce ' + wethHandshakeNonce + ': ' + wethHandshake + ' (' + wethPayload.status + ')');
  console.log('wrote deploy/handshake-usdc-unsigned-txs.json and deploy/handshake-weth-unsigned-txs.json');
}

main();
