# EWB private credit agreement — 500,000 USDC cumulative facility (HOLD)

Draft source only. No deployed handshake, signed agreement, verified lender
authorization, live funding or legal enforcement is established by this branch.


## Current owner instruction — Ballet debt account; no bespoke LTV (27 Dec 2026)

This section supersedes older route descriptions and artifact limitations below.
- Ballet is the actual selected debt account and delegator; the wrapper is the
  delegatee and sole authorized settlement recipient is Ballet. The constructor
  now permits Ballet as provider. No new V1 borrower is assumed.
- Exact tranche delegation is mandatory in Ballet mode. Initial amount is
  10000000000 (10,000 USDC); each later draw requires its own exact allowance.
  The 500000000000 lifetime cap remains non-revolving.
- `bindAndDrawAsBallet(Agreement)` lets Ballet accept its own deed commitment
  and draw atomically after delegation; it does not establish independent
  lender consent. Selector 0xc0f7bc13. All steps revert together.
- Removed the custom 124% book coverage gate and ETH/WETH price reference.
  No custom LTV, asset-specific funding step, or minting requirement is added.
  Exact 761/871 active Epic lock and 730-day term remain; declared 630 ETH
  face is not Aave borrowing capacity. Native Aave borrowing and collateral
  requirements and separate wrapper projected/post-draw HF >= 2.0 remain.
- Local source-only compilation: creation 16603 bytes, runtime template
  15108 bytes. Verification artifacts regenerated; isolated Foundry synthetic suite: 30 passed, 0 failed, 0 skipped. No deployed address or
  Etherscan Write Contract page exists for this wrapper. Actual lock, deed,
  capacity and exact allowance must be verified before live execution.
- Financial HOLD. No signature, deployment, or broadcast.


## Confirmed requested scope (27 Dec 2026)
- Ethereum Mainnet; Aave V3 USDC variable debt (interestRateMode 2).
- 500,000 USDC non-revolving cumulative cap (500000000000 base units).
- First tranche exactly 10,000 USDC (10000000000); subsequent amounts and
  dates not specified. The draft enforces first draw and cumulative cap only;
  later amounts are flexible within remaining cap and actual approved allowance,
  pending explicit agreement of any more restrictive tranche schedule.
- Rights 761 and 871, declared 315 ETH each, combined 630 ETH; 730-day security
  term; no custom LTV or 124% book coverage gate; HF >= 2.0 on
  each tranche; exact payout to Ballet 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf.
- No WETH supply step is requested. Code does not supply, approve, transfer,
  require or select WETH collateral. No ETH/WETH price read is required by the wrapper.
- Repayment of actual variable debt plus interest is separate. Repayment never
  replenishes the cumulative cap. No ERC-6551, new vault replacement, deployment,
  signature, broadcast, broad approval, or modification to existing locks.

## Historical adapter evidence and route separation (superseded provider selection)
Main's EWBTwoRightDeedBinding checks the existing V1 borrower account
0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D, which the owner names as proposed
debt account. Its own borrow is reported as owner-only and self-borrowing; that
deployed borrower does not consult the prototype. The new handshake is a
separate delegated route: provider must be the actual Aave debt account that
authorizes the handshake; the named V1 address is a candidate, not certified.
Do not assume it can call approveDelegation, acceptCredit or ERC-1271.
The repository's abi/EWBMintingRightsVault.json lists WhaleVault-style methods
and is not reliable proof of the borrower's authorization interface.
The separate gateway record also reports a caller/allowance/debt-account
mismatch; do not substitute gateway or Delta addresses for this candidate.
The recorded existing 10,000 USDC approval is Ballet to Ballet; it does not
authorize the proposed private lender path. There is no recorded deployed
handshake address. Latest fresh certification reported RPC secret unavailable.

The previous docs/EWB-Drawdown-Bundle.txt describes WETH-backed Route B and
315 ETH for an earlier design. The owner has now specified USDC variable debt,
no WETH supply step and two rights, so that document must not be treated as a
current executable instruction. The main origination register's separate
1m proposal is unchanged, not relied upon for this 500k draft.

## Private agreement and state transitions
1. Verify the real existing Whale V1 lock contains exactly 761 and 871, both
   unminted, assigned Epic and locked through the signed expiry at least 730
   days after binding. The snapshot does not establish legal title, enforceable
   custody, mint prevention, global lien priority, or liquidation authority.
2. EIP-712 domain: EWB Private Credit Agreement, version 1, chainId and deployed
   verifying contract. Message binds provider, Ballet, facilityCap, initialDraw,
   deedHash, evidenceHash, termsHash, lockId, expiresAt and acceptanceDeadline.
   termsHash commits to privately agreed interest, schedule, repayment, default,
   and release terms; those terms are not supplied or enforced by this prototype.
   Private documents and credentials stay off GitHub; public-chain hashes,
   identities, limits and transactions are not private.
3. Ballet may call bindDeed(Agreement); the actual provider must then call
   acceptCredit(digest) through a reviewed authority path or provide a valid
   ERC-1271 signature (EOA typed signature also supported). Ballet can instead
   call bindAndAcceptAgreement with the provider's authorized signature in one
   binding transaction. No draw happens during acceptance.
4. The actual provider must have enough eligible Aave collateral and borrowing
   power, verified using getUserAccountData and current USDC oracle price.
   Allowance must cover the requested draw and not exceed remaining facility.
   Ballet mode requires exact tranche delegation; external providers may grant up to the remaining cap. No delegation is
   fabricated by this agreement. Initial acceptance verifies only the initial
   draw's capacity, not a funded commitment of 500,000 USDC.
5. Each separate Ballet-authorized borrowAndForward(amount) rechecks security,
   actual allowance, available borrows, projected
   HF >= 2.0 including existing debt, and actual post-borrow HF >= 2.0. It
   borrows on behalf of the provider, confirms allowance consumption/debt
   increase, and checks exact USDC transfer to Ballet. Any failure rolls back
   the draw and cumulative accounting. Provider can cancel undrawn capacity.
6. No release/default or repayment accounting is implemented. Full legal
   authority and technical security enforcement remain separate mandatory gates.

## Historical self-audit / verification
- 25 synthetic fixture tests cover agreement, role authorization, cap, first
  tranche, repeated tranches, coverage, cancellation, health and rollback.
  Mock state does not certify funding. Local Forge execution: 25 passed, 0 failed,
  0 skipped (27 Dec 2026). Full repository and Mainnet fork remain separate gates.
- ABI/source identity and current deployed state must be read independently,
  especially V1 provider signer and delegation path. Missing RPC is not zero
  collateral or proof of readiness. Do not use the candidate as a real lender
  until authenticated and authorized.
- Do not merge into production, deploy, sign or broadcast based on this draft.
  Financial HOLD / NO-GO.


## Etherscan wrapper: delegated USDC only (source-only, HOLD)
The wrapper itself is the delegatee. The real debt account is the delegator;
the actual Aave variable USDC debt token is
0x72E95b8931767C79bA4EeE721354d6E99a61D004.
The Aave Pool 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2 supplies USDC
to the wrapper on borrow; the wrapper forwards it to Ballet only.
No WETH supply, approval, transfer or minting step is introduced.

- The constructor requires the confirmed provider address and verified runtime
  code hashes for the specified Whale and NFT. Do not substitute a guessed
  provider or the Aave Pool. Ballet is now permitted as elected provider.
- After an independently approved deployment, verify the exact compiled artifact
  on Etherscan using Solidity Standard JSON Input, matching Foundry's settings
  (0.8.19, Paris, optimizer 200, viaIR true) and real constructor arguments.
  An Etherscan Write Contract page does not exist until an actual deployment
  and verification. No address or bytecode is fabricated here.
- The provider must independently grant allowance to that deployed wrapper.
  Read borrowAllowance(provider, wrapper) on the debt token and the provider's
  current Aave position before proposing any transaction.
- Initial draw entrypoint: bindAcceptAndDraw(
  (bytes32 deed, bytes32 evidence, bytes32 terms, uint256 idOfLock,
  uint256 expiry, uint256 deadline), bytes providerSignature).
  It is nonpayable and only callable by Ballet. It binds the signed deed
  commitments, verifies provider consent and the active lock, and uses the fixed
  initial amount of 10000000000 (10,000 USDC). The provider must support a valid
  EIP-712 EOA signature or ERC-1271 contract signature for this path. If not,
  use the separate provider-authorized acceptance flow only after independently
  verifying that authority. All state and settlement revert on any failure.
- Later tranches: borrowAndForward(uint256 amount) within the remaining cap,
  after checkDraw(amount). Check actual USDC credited, provider debt and consumed
  allowance. No fee, WETH or ERC-6551 operation is included.
- Today's 04:24:11 UTC transaction
  0x90a8b0394e0509bd84d57d4276fae3d062830e1f8820c9241b6e5bdf832aa095
  was independently inspected on Etherscan; its event grants 10,000 USDC from
  Ballet to Ballet, not to this wrapper.
- Before releasing any signable payload, run the complete Forge suite and
  authenticated Mainnet simulation with the real provider, real deed documents
  and verified lock. The three new atomic-path tests passed in the local wrapper suite. No transaction is ready to sign. No deployment,
  broadcast or funds movement has occurred. Legal enforceability and eligible
  Aave borrowing capacity remain distinct prerequisites.


## Local compile and test evidence — 27 Dec 2026 (HOLD)
- Solidity 0.8.19+commit.7dd6d404, Paris, optimizer 200, viaIR enabled.
- Forge 1.7.1; isolated EWBDeedCreditHandshakeTest suite, pinned forge-std
  submodule 0f3a88a9538104c733032f353a1b29d91efc727d.
- 25 tests passed, 0 failed, 0 skipped. Synthetic fixtures, no fork or live
  provider. The test source/dependencies were retrieved from GitHub with an
  extra trailing newline during local staging; no executable code changed.
  Exact GitHub source bytes were then independently compiled into the package.
- Source-only compile succeeded: creation bytecode 16,633 bytes, runtime
  template 15,120 bytes (before immutables are filled at deployment).
- Etherscan verification input: verification/EWBDeedCreditHandshake.standard.json
  (both source files, exact GitHub source bytes, optimizer settings).
  Contract name: contracts/EWBDeedCreditHandshake.sol:EWBDeedCreditHandshake.
  Initial selector: 0x4eb0be4a. Later tranche selector: 0x3f87c788.
- This is not the full repository CI suite: the earlier branch push checks
  reported failure, and authenticated Mainnet simulation is not established.
- Deployment, real provider authorization, exact deed hashes/lock, and the
  Etherscan Write Contract address are still unset. Financial HOLD.


## Historical follow-up: explicit Etherscan read interface (27 Dec 2026)
Owner-confirmed intended debt account: 0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D.
The deployed V1 borrower is live and unchanged; its verified ABI does not
expose an independent delegation or ERC-1271 authorization entry point.
Do not deploy a wrapper assuming otherwise. The wrapper's provider setter
remains constructor-only, and the agreement template leaves the executable
provider field unset pending proof.

Added two read-only methods: creditSnapshot() reports the precise provider,
delegatee (this), Pool, Ballet, USDC borrow allowance and Aave account data;
drawdownReadiness(amount) reports success or raw revert data from checkDraw
after agreement acceptance. Neither function modifies or pauses live
contracts, nor certifies legal enforcement or a future successful borrow.
For the initial atomic draw, simulate bindAcceptAndDraw separately with the
actual signed terms and delegation.

Exact current GitHub source compiled with Solidity 0.8.19 / Paris / optimizer
200 / viaIR. Creation bytes 17,290; runtime template 15,770. Refreshed Standard
JSON verification input in the same source commit a1db962.
Local isolated Foundry suite: 26 passed, 0 failed, 0 skipped, including a new
read-only route snapshot and missing/revoked-delegation test. No live fork,
deployment or signed transaction. No WETH operation.


## Historical owner election and superseded artifact blocker (27 Dec 2026): Ballet as delegator — Option A

The owner has elected Option A: Ballet `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`
is the debt account and the Aave delegator; the vault `0x2E4C…2738D` is out of
the borrow path.

- Route: WETH collateral supplied to Aave with `onBehalfOf = Ballet`; Ballet signs
  `approveDelegation(wrapper, amount)` itself on the USDC variable debt token
  `0x72E9…1D004`; the wrapper calls `Pool.borrow(USDC, amount, 2, 0, onBehalfOf =
  Ballet)` and forwards the USDC to Ballet in the same transaction; the deed and
  `app/origination-register.json` name Ballet as debtor/delegator.
- **Blocker in this exact artifact:** the constructor rejects Ballet as provider —
  `provider_ == address(0) || provider_ == BALLET || provider_ == address(this)`
  reverts `Configuration()`. This compiled package (commit `97ed08e`) therefore
  cannot be deployed for Option A; the constructor must be amended to allow
  `provider_ == BALLET` and the artifact recompiled and re-verified. The EOA
  EIP-712 path in `_validSignature` already supports Ballet; `acceptCredit` and
  `cancelCredit` (msg.sender == provider) are callable by Ballet directly.
- The companion `EWBTwoRightDeedBinding` hardcodes `MINTING_VAULT = 0x2E4C…2738D`
  for its funding snapshot and is not used on this route.
- Delegation state on chain (block 26,721,220): Ballet → Ballet 10,000 USDC
  (`0x90a8…a095`) and Ballet → `0x2E4C…2738D` 10,000 USDC (`0xe68f40…5245`,
  block 26,720,015). Neither names the wrapper. The wrapper's `_credit` requires
  `amount <= borrowAllowance(provider, wrapper) <= remainingFacility()`, so cap
  the delegation to the planned draw (never unlimited).
- Guards move into the wrapper / Ballet: lock over 761 and 871 on Whale V1 with
  Epic tier 0, face 630 ETH, active expiry ≥ 730 days (`_security`); pre- and
  post-borrow HF ≥ 2.0 with projected HF ≥ 2.0 (`_credit`, `_borrowAndForward`);
  124% book coverage and the non-revolving 500,000 USDC cap; Aave's own LTV and
  liquidation threshold now apply to Ballet's account, which carries the debt and
  liquidation risk directly. HOLD; nothing signed, deployed or sent.


## Live route and outstanding actions (27 Dec 2026, block 26,721,334)

Flow: Ballet (delegator, Aave debt account) → deployed `EWBDeedCreditHandshake`
wrapper (checks deed, locked rights 761/871 and exact delegation) → Aave V3 Pool
(borrows USDC variable mode 2, `onBehalfOf = Ballet`) → 10,000 USDC transferred to
the Ballet wallet in the same transaction. The 500,000 USDC facility is a
non-revolving ceiling: after the first 10,000 draw, `remainingFacility` is 490,000.

1. Confirm the deed lock on Whale V1 `0x7048…07529` over 761 and 871 (Epic tier 0,
   locked, face 630 ETH, expiry ≥ 730 days). At block 26,721,306: `lockCount` 0,
   both tokens untiered and unlocked, `tokenIdToLockId` 0.
2. Deploy and verify the compiled wrapper (`f882e80`; creation 16,603 bytes,
   runtime template 15,108 bytes). Constructor: `provider_ = Ballet`,
   `whaleHash_ = 0x707a799d…bf0e27`, `nftHash_ = 0xacb48009…02fae0`; see
   `docs/EWB-Etherscan-Deploy-And-Verify.md` and
   `verification/EWBDeedCreditHandshake.artifact-manifest.json` for the encoded
   arguments and Standard-Json verification input.
3. On the USDC variable debt token `0x72E9…D004`, Ballet calls
   `approveDelegation(deployedWrapper, 10000000000)` — exactly 10,000 USDC. The
   wrapper's Ballet mode requires the allowance to equal the tranche, and the
   borrow consumes it to zero. The existing 10,000 USDC approvals (Ballet → Ballet,
   Ballet → `0x2E4C…2738D`) are borrowing permission, not funds, and name neither
   the wrapper.
4. Verify Ballet's eligible Aave borrowing capacity: any Aave-listed collateral
   works (not only WETH). At block 26,721,306 Ballet reads collateral 0, debt 0,
   HF at maximum; the wrapper needs `collateral != 0`, available ≥ draw, HF ≥ 2.0
   and projected post-draw HF ≥ 2.0, so Aave reverts until collateral is supplied
   with `onBehalfOf = Ballet`.
5. Ballet signs `bindAndDrawAsBallet(...)` (selector `0xc0f7bc13`) on the deployed
   wrapper; it binds the deed, accepts as Ballet (not independent lender consent),
   borrows and forwards the USDC to Ballet atomically.

Wrapper undeployed, deed unsigned, nothing signed or sent. HOLD stands.


## Oracle requirement added (27 Dec 2026)

The wrapper is now oracle-backed: `_security()` calls `_oracle()` on every bind,
accept, readiness check and draw (commit after `f882e80`).

- Oracle: `EWBGorillaOracle 0x5A82A37899219f58cBd21D7F1873554eb5A21bEe` (verified
  Sourcify 43136215; owner is Ballet; `ETH_USD_FEED` is Chainlink ETH/USD
  `0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419`; `chainlinkMaxAge` 3,600 s;
  `manualFloorMaxAge` 604,800 s; `MAX_MANUAL_FLOOR_NO_TWAP` 50 ETH; deviation
  500 bps; `ewbPool` currently zero so the TWAP path reverts "Pool not set").
- `_oracle()` requires `getFloorPriceETH() > 0`, `getETHUSDPrice() > 0`, and
  `floorEth <= 315 ether` (the floor per right must not exceed the declared
  315 ETH face of each right in the 630 ETH lock). It reverts `OracleUnavailable()`
  when a value is zero or the floor exceeds the face; when the oracle's own
  freshness check fails, its revert bubbles up ("Manual floor price is stale —
  owner must update").
- Live state at block 26,721,365: `getFloorPriceETH()` reverts because
  `manualFloorETH` = 4.29 ETH was set at `manualFloorSetAt` = 1796540843, older
  than `manualFloorMaxAge` (604,800 s); `getETHUSDPrice()` answers positive.
  Until the owner calls `setManualFloor(<fresh floor in ETH>)` on the oracle, the
  wrapper's bind and draw revert. `ewbPool` is zero while `pendingPool`
  `0x86cafd03d427681ce9b6854392bdb13d7290897f` is queued.
- Fork test: `EWBWhaleVaultV2/test/EWBDeedWrapperOracleRequirementsFork.t.sol`
  checks the wiring, freshness/price behaviour and Aave oracle/threshold
  preconditions against live Mainnet state; it skips without an RPC.
- The verification package (creation bytecode, runtime template, ABI, Standard
  JSON, manifest) was compiled before this oracle change and must be regenerated
  before deployment or Etherscan verification.
