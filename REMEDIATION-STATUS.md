# Remediation status — three-right EWB lock

Status: **HOLD**. Nothing here has been deployed, signed, minted, transferred
or approved on chain. Everything below is source and fork-tested code in this
repository; the live contracts `0x0c06…e3A4` (collection), `0x7048…07529`
(verified vault), `0x7B9f…9A08` (unverified clone) and `0x5a82…1bEe` (oracle)
are unchanged. The pinned values and the per-token ERC-6551 allocation rule
are in `DEV-PIN.md` — read it first and do not drift from it.

## 0. Test report

- Verified code commit: **`729868c`** on `main` (atomic bind and finance):
  Forge **141/141** (11 suites, 0 failed, 0 skipped), job `156554703702`,
  including `testBindAndFinanceBindsAndLendsInOneTransaction`,
  `testBindAndFinanceRevertsTheBindWhenFinanceFails`,
  `testBindAndFinanceIsOwnerOnlyAndPaused` and the unchanged
  `testFinanceIsOwnerOnly` (a third party still reverts `NotOwner`);
  broadcast-context job `156554703929` passed; preflight job `156554703474`
  passed. `a158603` (the same contracts with a test compile error) passed
  broadcast-context and preflight; the rollback test's `getLock` tuple was
  the only fix in `729868c`. Replaces the earlier prototype note below.
- Prototype note, now verified: atomic bind and finance. `EWBWhaleVaultLifecycle`
  gains `bindAndFinance(lockId, tokenId, borrower, principalUsdc)` (onlyOwner,
  nonReentrant, whenNotPaused): it runs the same `_bind` as `bindRight` (now
  extracted) and then calls the bridge's `finance`, so the bind and the loan
  succeed or revert together in one transaction. `EWBCreditBridge.finance` is
  now callable by the owner **or** the configured vault (`vault`, set by
  `setVault`; any other caller still reverts `NotOwner`), the vault checking
  that the bridge is its `creditBridge`. This removes the same-block
  requirement that came from `dueAt = block.timestamp + termSeconds` against
  `expiresAt = boundAt + LOCK_TERM`: the loan is now always reported at
  `boundAt`, so `dueAt == expiresAt`. Term 365 days, LTV 8100, deviation 500,
  the per-lock cap, the allocation and every bridge check are unchanged.
  New tests in `test/EWBLifecycle.t.sol`:
  `testBindAndFinanceBindsAndLendsInOneTransaction` (state Financed, dueAt ==
  expiresAt, borrower paid, debt on the bridge, stranger still refused
  `NotOwner`), `testBindAndFinanceRevertsTheBindWhenFinanceFails` (a
  zero-borrower finance leaves the right Reserved, token unlocked, no link,
  no debt) and `testBindAndFinanceIsOwnerOnlyAndPaused`.
- Verified: broadcast-context check on **`cb463db`** — job `156538064565`,
  Foundry **1.11.0** pinned, on a **LOCAL anvil Mainnet fork** (chain 1,
  administrator impersonated, `--unlocked`; no real key, no Mainnet
  transaction, no funds moved):
  - broadcast from a non-admin sender: refused `NotAdministrator`;
  - broadcast from the administrator with `EWB_SIMULATE_FUND=true`: refused
    `SimulationFlagDuringBroadcast` — a real `ScriptBroadcast` context (6);
  - broadcast from the administrator without the flag: `ONCHAIN EXECUTION
    COMPLETE & SUCCESSFUL`; four creations on the fork with code
    (`0xCe3f…f0FC` 5,218 bytes, `0xFa12…22D6` 3,743, `0xD0f2…6288` 17,751,
    `0xb84F…0C99` 14,346);
  - read back on the fork: `bridge.whaleVault()` = vault,
    `vault.creditBridge()` = bridge, `bridge.termSeconds()` =
    `vault.LOCK_TERM()` = 31536000, `bridge.owner()` = `vault.owner()` =
    `0xc82A…46cf`;
  - `--resume` with the flag: **completed without re-running the script**
    (the flag had no effect) — resume only submits the prepared transactions
    and, per `forge script --help`, does not simulate the script again, so
    the gate ran at preparation time in the broadcast context; the
    ScriptResume (7) branch is kept for the case the script does re-run.
  The same commit's preflight passed (job `156538064427`, dry run accepted
  the flag, which confirms the dry-run context is 5 in 1.11.0).
  Earlier in the sequence `38f64b8` passed Forge tests (job `156520090614`)
  and preflight (job `156520090833`).
- Verified code commit: **`57a6075`** on `main` (preflight placeholder fix):
  Forge job `156516050911` and preflight job `156516051014` both passed;
  preflight block **26676085**, timestamp **1797823895**, 0 failures;
  `EWBWhaleVaultLifecycle deployment gas estimate = 3951558`, total
  creation estimate 9,362,714 gas, shortfall 0.000348831 ETH at 57,895,435
  wei gas price; dry run `SIMULATION COMPLETE` (script gas 12,812,101,
  required 0.001483524090700052 ETH). **Pinned Foundry: 1.11.0** (commit
  `a85487150c92bfc121bd8e574288c60373253c0c`, built 2026-12-17) — now set
  explicitly in all three workflows (`version: v1.11.0`).
- Context fix after reading Foundry 1.11.0's own
  `crates/cheatcodes/spec/src/vm.rs`: `ForgeContext` in 1.11.0 is
  `TestGroup 0, Test 1, Coverage 2, Snapshot 3, ScriptGroup 4,
  ScriptDryRun 5, ScriptBroadcast 6, ScriptResume 7, Unknown 8` — there is
  no `Script` entry, and **7 is ScriptResume, not ScriptBroadcast** (the
  earlier constant 7 would not have refused the flag in a real broadcast).
  `DeployFreshRules` now refuses the flag in broadcast (6) and resume (7)
  and refuses it in any context that is not positively the dry run (5)
  (`SimulationNotInDryRun`), so a shifted enum fails loudly. New workflow
  `.github/workflows/broadcast-context.yml` runs the script on a LOCAL
  anvil Mainnet fork (admin impersonated, `--unlocked`, no Mainnet
  transaction, no real key): non-admin broadcast refused, flag + broadcast
  refused, admin broadcast succeeds and the four contracts and their links
  read back on the fork, then resume recorded. Awaiting that run.
- Verified code commit: **`b2bca7a`** on `main` (the gate fixes): Forge
  **138/138** (11 suites, 0 failed, 0 skipped), job `156514513801`, fork
  block 26676064; preflight job `156514513287`, block **26676064**,
  timestamp **1797823643**, 0 failures, dry run `SIMULATION COMPLETE`
  (estimated script gas 12,812,101, required 0.00116108922210642 ETH; max fee
  0.09062442 gwei); predicted addresses unchanged (`0xCe3f…f0FC`,
  `0xFa12…22D6`, `0xD0f2…6288`, `0xb84F…0C99`). Creation-bytecode hashes at
  this commit: `EWBTokenBoundAccount` `d5e91c73…1f449` (5,250 bytes),
  `EWBFloorOracleFresh` `fb11d2a5…8427f` (4,194 bytes),
  `EWBWhaleVaultLifecycle` `4b359eba…940c8c` (18,130 bytes),
  `EWBCreditBridge` `5e40539d…63fa6` (14,416 bytes),
  `EWBBackingVerifier` `c23ed148…cff1b` (3,140 bytes). This run's preflight
  printed `EWBWhaleVaultLifecycle deployment gas estimate = Unavailable`
  and `deployer ETH cover = Unavailable`: the vault constructor requires the
  account implementation to have code (`AccountImplementationNotDeployed`
  otherwise), and the recorded predicted implementation has no code at the
  pinned block, so the standalone `eth_estimateGas` reverted. The preflight
  now substitutes a code-bearing placeholder (WETH) for that estimate only,
  labelled as gas only, and lowercases the constructor arguments; the
  broadcast run itself is unaffected because the script deploys the
  implementation first. Pending that one preflight fix; nothing newer is
  verified yet.
- Earlier verified code commit: **`10f311c`** on `main` (the helper-split deploy
  script, now compiling): Forge **126/126** (10 suites, 0 failed, 0 skipped),
  job `156508530031`, fork block 26675985; preflight job `156508530798`,
  block **26675985**, timestamp **1797822695**, 0 failures, dry run
  `SIMULATION COMPLETE` with the predicted addresses unchanged, script gas
  12,812,101, required 0.001596296408695668 ETH, Foundry 1.11.0. Forge on
  `b62e125` (the first gate commit) compiled and its preflight passed (job
  `156512843438`), but its 12 new gate tests failed on `expectRevert(bytes4)`
  semantics, now switched to `expectPartialRevert`; the term rules now take
  their values as arguments (`_validateTermsWith`) so the tests mutate no
  environment variables.
- Deploy-script gate fixes (verified at **`b2bca7a`** above; the preflight
  lowercase fix is the one part still pending): on top of `10f311c`:
  (1) the administrator check is never bypassed —
  `EWB_SIMULATE_FUND` only funds the simulated sender and is refused in a
  broadcast run by reading Foundry's `isContext(ScriptBroadcast)`
  (`SimulationFlagDuringBroadcast`; if the context cannot be read the run
  reverts `BroadcastContextUnavailable`); (2) `EWB_TERM_SECONDS` must equal
  `LOCK_TERM_SECONDS = 365 days`, no other non-zero value; (3) the oracle
  tier floors are read back after setting; (4) after
  `vault.setCreditBridge(bridge)` the script reads the links back
  (`bridge.vault()`, `bridge.whaleVault()`, `vault.creditBridge()`,
  `bridge.termSeconds() == vault.LOCK_TERM()`), reverting
  `LinkMismatch`/`TermMismatch`. The gate and term validation moved to
  `DeployFreshRules` (inherited by `DeployFresh`) so they are tested on
  their own in `test/DeployFreshGate.t.sol` (12 tests: sender gate with and
  without the flag, broadcast cases, wrong chain, 365-day term, required
  per-lock cap, LTV and deviation bounds). The preflight now reads
  `vault.LOCK_TERM()` and compares it with the bridge term;
  `DEPLOYMENT-MANIFEST.md` §6 records that the run is not atomic and each
  hash and address must be recorded. `10f311c` itself splits `DeployFresh.run` into
  private helpers so the dry-run build no longer hit `Stack too deep` at
  `creditBridge.setOracle(oracle)` (the failure on `140d687`, which first
  switched the script to `EWBWhaleVaultLifecycle`); same deployments, same
  owner-only configuration calls, same events and errors.
- Verified code commit: **`5506450`** on `main` (adds the lifecycle vault
  `EWBWhaleVaultLifecycle`, the account lien in `EWBTokenBoundAccount`, the
  bridge status reporting and `test/EWBLifecycle.t.sol`; see
  `LIFECYCLE-ARCHITECTURE.md`). Forge **125/125**, job `156502142813`;
  preflight 0 failures, job `156502142523`. The earlier `cd07140` run
  (113/113, LTV 81% dry run) is kept below as the recorded baseline for the
  deploy script.
- Verified code commit (baseline): **`cd07140`** on `main` (source baseline
  `b612090`; scripts and docs after it). It carries the owner-set **LTV 81%
  (8100 bps)** in the deploy script and preflight expectations, the
  reserve-first controlling procedure for tokens 4283 (22 ETH), 5919 and 6037
  (315 ETH each) with 6234 spare, and the candidate-token check.
- GitHub Actions run: **Forge tests passed — 113 of 113 tests, 0 failed, 0
  skipped**, job `156329784350`.
- Preflight on the same commit: job `156329783789`, block **26673363**,
  timestamp **1797791051**, 0 failures; tokens 4283, 5919, 6037, 6234 all read
  `ownerOf = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`; the deployment
  script dry run passed with `EWB_LTV_BPS=8100`, `EWB_MAX_DEVIATION_BPS=500`,
  `EWB_MAX_PER_LOCK_USDC=100000000000` (100,000 USDC, dry-run input only) and
  funding skipped. Dry-run estimate: 11,243,255 gas, 0.001491651331886115 ETH
  at max fee 0.132670773 gwei; predicted addresses unchanged (`0xCe3f…f0FC`,
  `0xFa12…22D6`, `0xD0f2…6288`, `0xb84F…0C99`). Creation gas at block
  26673363: 8,146,332 total (0.000529812 ETH; shortfall 0.000336585 ETH
  against the wallet).

## 3d. Adviser operational notes — addressed in `aa9c999`

| Note | Change |
| --- | --- |
| Funding address skipped if unset | Kept optional for the four deployments but explicit: the script emits `Skipped("fundingAddress: setFundingAddress before finance")`; the bridge cannot finance until it is set. Pending: the owner names the funding address. |
| Script defaulted the per-lock cap to 200,000 USDC | `EWB_MAX_PER_LOCK_USDC` now has **no default**: the script reverts `MissingConfig` unless it is supplied; the owner approves the value (CI dry run uses 100,000 USDC). |
| Max deviation not set explicitly | The script now calls `setMaxDeviationBps` with `EWB_MAX_DEVIATION_BPS` (default 500, validated 1–10000) and emits `Configured("maxDeviationBps", …)`; the preflight compares the deployed `maxDeviationBps`, `ltvBps`, `maxPerLockUsdc` and `termSeconds` against the approved expectations once `BRIDGE_ADDRESS` is supplied. |

## 0a. Earlier verified runs

- `b612090`: Forge 113/113 (job `156308227371`, fork block 26673042) — the
  source baseline with the fresh-oracle/bridge fix, 8 integration tests and the
  deploy script. Preflight + dry run: job `156308227670`, block 26673041.

## 1. What each finding now has

| Finding | Fix | Source | Proof in tests |
| --- | --- | --- | --- |
| F-1 the collection does not enforce the vault lock | The collection is not replaced and not claimed to enforce the lock. The fresh vault reserves a right before mint and binds it to the **actual** minted token ID, so no guessed ID is booked; minting stays the collection's random-ID public mint. Collection-owner cooperation (pause or airdrop) is still an operational step, not a code change. | `EWBWhaleVaultFresh.reserveRight` / `bindRight`; `REMEDIATION-SPEC.md` R3 | `testForkCollectionMintAndPausedBehaviour`, `testReserveBeforeMintThenBindActualId`, `testBindRejectsForeignMintedAndAlreadyBoundToken` |
| F-2 verified vault `tiersLocked == true` | A fresh source is provided; tiers are unlocked at construction and can be frozen with `lockTiers()`. | `EWBWhaleVaultFresh.setTokenTiers` / `lockTiers` | `testThreeRightsLockWithPerTierFloors`, `testInvalidTierIsRejected` |
| F-3 single 4.29 ETH floor cannot price 22 and 315 ETH | Each right is priced against **its own tier floor** from `oracle.getTierFloorETH(tier)`. The ±5% rule is unchanged and face-relative: 22 ETH accepts 20.9–23.1 ETH, 315 ETH accepts 299.25–330.75 ETH. Missing, stale or zero floor reverts `Unavailable()` and is never read as zero. The fresh oracle keeps a floor per tier and its no-TWAP cap defaults to 500 ETH so the 315 ETH floor can be set; a TWAP source, when configured, is cross-checked at ±5%. | `EWBWhaleVaultFresh._checkFace` / `_tierFloor`; `EWBFloorOracleFresh` | `testOneFloorCannotPriceBothTiers`, `testDeviationBoundaries`, `testMissingStaleAndZeroFloorRevertsUnavailable`, `testStaleOrZeroEthUsdRevertsUnavailable`, `testNoTwapCapAndTwapDeviation` |
| F-4 duplicate token IDs double-count face | Duplicates are rejected within one call and across calls. | `EWBWhaleVaultFresh._validateBatch`, `setTokenTiers`, `tokenIdLocked` | `testDuplicateTokenIdsAreRejected` |
| F-5 tiers unvalidated, no 636/640 exclusion, no owner/existence check | Tiers must be 0–3 (EPIC 0, SUPER_RARE 1, RARE 2, STANDARD 3); `[1,0,0]` prices 22 / 315 / 315 ETH; any other tier is refused. 636 and 640 are refused on-chain. `ownerOf` must answer and return the administrator wallet `0xc82A…46cf`; an unminted token is refused (the collection publishes no unminted record). | `EWBWhaleVaultFresh.setTokenTiers`, `_tokenOwner`, `_validateTokenForLock` | `testTokenIds636And640AreExcluded`, `testInvalidTierIsRejected`, `testTokenMustBeMintedTieredAndOwnedByAdmin` |
| F-6 missing debt guard, swallowed callback, undeclared cap | `TOTAL_CREDIT_ETH` (6,391 ETH) and a 700 ETH per-lock maximum are enforced; a lock needs a purpose and a future expiry (or a recorded zero-expiry decision). Unlock, liquidation and revalue read the bridge; unlock is refused while debt is outstanding; revalue is refused below `requiredFaceETH`; a failing bridge read or `onLock`/`onUnlock` callback reverts the vault's call. The LTV is the bridge owner's discretionary `ltvBps` setting (it is locked while USDC is outstanding), so the required face is derived from the current LTV rather than a fixed ratio. | `EWBWhaleVaultFresh.unlockMintingRights`, `liquidateLock`, `revalueLock`, `_debtOf`, `_requiredFace`, `_onLock`, `_onUnlock`; `EWBCreditBridge.whaleVault` / `outstandingDebt` / `requiredFaceETH` / `onLock` / `onUnlock` | `testUnlockRefusedWhileDebtOutstanding`, `testBridgeFailuresAreSurfacedNotSwallowed`, `testRevalueRefusedBelowBridgeRequirement`, `testBatchAndTotalLimits`, `testPurposeAndExpiry`, `testWhaleVaultOutstandingDebtAndRequiredFaceViews`, `testRequiredFaceFollowsTheDiscretionaryLtv` |
| F-7 credit bridge miswired | `setCreditBridge` is owner-only, one-time, refuses a non-contract, and accepts the bridge only when its `whaleVault()` points back at the fresh vault. | `EWBWhaleVaultFresh.setCreditBridge` | `testCreditBridgeIsVerifiedAndSetOnce` |
| F-8 ERC-6551 implementation not deployed | The fresh vault refuses an implementation with no code, requires each token's account to already exist at the canonical registry's `account()` with code and `token()` bound to chain 1, the collection and the token ID, and requires that account's own WETH balance to cover the right's face before binding (`BackingShort` otherwise). WETH backing is read per account by `EWBBackingVerifier`; empty code prints `Not deployed`, never zero backing. On the live chain the recorded implementation `0xCe3f…f0FC` still has 0 code bytes — it must be deployed before accounts exist. | `EWBWhaleVaultFresh._boundAccount`, `_requireBacking`; `EWBBackingVerifier` | `testAccountMustExistAndBeBound`, `testVaultRequiresTheDeployedAccount`, `testBindingRequiresEachRightsOwnWeth`, `testBackingIsReadPerAccountAndNotDeployedIsNotZero`, `testThreeRightBackingIsSummedOnlyWhenAllConfirmed`, `testForkThreeRightsInERC6551EndToEnd` |
| F-9 collection value / ownership | Recorded as evidence in `DEEP-AUDIT-THREE-RIGHTS.md`; collection unchanged. | — | `testForkCollectionMintAndPausedBehaviour` |

## 2. Locking, minting and the ERC-6551 account

The three rights are **22 ETH / 315 ETH / 315 ETH (652 ETH)**; each right has
its own ERC-6551 account and its own WETH backing, never pooled.

- **The token needs an ID before it can be locked by ID, and the ID does not
  exist before the mint.** The collection mints random IDs from its private pool
  (`mint`, `airdropList`, `airdropUser`), and it does not read any vault
  (F-1). The fresh vault therefore supports both orders:
  1. **Lock after mint (by ID).** Mint the actual token IDs to the
     administrator wallet, then `lockMintingRights(ids, purpose, expiresAt)`.
     Each ID is read with `ownerOf`, must not be 636 or 640, and must be
     tiered; its ERC-6551 account must already exist and hold its own WETH, and
     is then bound.
  2. **Reserve before mint, bind after.** `reserveRight(tier, purpose,
     expiresAt)` records the right and its face with **no token ID**;
     `bindRight(lockId, tokenId)` names the actual minted ID afterwards. The
     ERC-6551 registry's `createAccount` does not require the token to exist,
     but the account address is derived from the token ID, so the vault does
     not pre-book a guessed ID: the account is opened for the actual token ID
     and funded with the right's own WETH **before** `bindRight`, which then
     reads its code, its `token()` binding and its WETH balance (`BackingShort`
     if the right's own account holds less than its face).
- **Liquidation is held in the ERC-6551 account.** `liquidateLock` marks the
  lock liquidated (past its term, or while bridge debt stands), moves no ETH,
  no WETH and no token, and names the token's own account as the liquidation
  recipient (`liquidationRecipient`). The WETH backing sits in the account and
  is read there; the vault never pays an EOA.
- **WETH is 1:1 redeemable ETH by `withdraw`, not USDC and not cash in the
  vault.** On the fork, `testForkThreeRightsInERC6551EndToEnd` deposits 22 /
  315 / 315 WETH into the three accounts from the accounts themselves,
  confirms all three independently, then withdraws 1 WETH from account 1 and
  confirms the ETH arrives in that account, not the administrator's EOA, and
  that account 2 still holds 315 WETH.

## 3. Tests and how they run

- `forge test` runs the unit suite in `test/ThreeRightsRemediation.t.sol`
  (`ThreeRightsRemediationTest`), no fork required, against mock collection,
  mock registry (same proxy bytecode and footer layout as the canonical
  registry), mock Chainlink feed, mock WETH and a mock credit bridge.
- With `FORK_RPC_URL` set (CI does this), the same file runs
  `ThreeRightsForkRemediationTest` against Ethereum Mainnet: the real
  collection `0x0c06…e3A4`, the real canonical registry and real WETH. It
  mints actual random IDs, locks the three agreed rights in the fresh vault,
  funds the three ERC-6551 accounts, verifies the backing and exercises the
  collection's mint/paused/airdrop behaviour. Nothing is broadcast: a fork
  test changes only the fork.
- `test/EWBCreditBridge.t.sol` covers the bridge guard views
  (`whaleVault`, `outstandingDebt`, `requiredFaceETH`, callbacks).

## 3a. Open review points

These are recorded, not hidden:

- **The oracle floor values are inputs, not evidence.** The fresh oracle
  checks that a floor exists, is fresh and is within ±5% of the right's face,
  and cross-checks ±5% against a TWAP when one is configured. It does not
  establish that 22 ETH or 315 ETH is the market floor: the 500 ETH no-TWAP
  cap only permits those values to be recorded. Before they are set on chain,
  the 22 ETH and 315 ETH floors need their own valuation evidence (a dated
  valuation report or market comparables), recorded beside the setter
  transaction.
- **A reservation does not reserve a token in the collection.** The collection
  has no vault reference (F-1) and allocates random token IDs. `reserveRight`
  records a right with no token ID; `bindRight` then accepts only the actual
  minted ID, read with `ownerOf`, held by the admin wallet, carrying the
  reserved tier, outside 636 and 640, and not already bound or locked
  (`testBindRejectsForeignMintedAndAlreadyBoundToken`). Another mint cannot
  take over a bound ID, but while a right is only reserved the collection can
  still mint any ID to any address; a token minted to someone else simply
  cannot be bound to the reservation.
- **The new remediation bytecodes are not in the CI hash list.** The job
  prints creation-bytecode hashes for three existing contracts only; a
  source-and-bytecode review of `EWBWhaleVaultFresh`, `EWBFloorOracleFresh`
  and `EWBBackingVerifier` is the next step after a passing full run.

## 3b. Adviser go-live list — source fixes pushed in this round

| Adviser requirement | Fix in source | Test |
| --- | --- | --- |
| Correct the Chainlink oracle interface | `EWBFloorOracleFresh` uses the canonical AggregatorV3 shape (`decimals`, `description`, `version`, `getRoundData`, `latestRoundData`) and refuses a non-zero round id, a positive answer, non-zero `startedAt`/`updatedAt`, `answeredInRound >= roundId`, a future `updatedAt` and an age over `chainlinkMaxAge`; any failure reverts `Unavailable()`. | `testChainlinkRoundValidation`, `testForkFreshOracleReadsTheRealChainlinkFeed` (reads the live oracle's Chainlink feed on the fork) |
| Correct the credit-bridge interface | The vault's bridge interface now matches the deployed bridge ABI in `EWB-Lock-Adapter/abi/EWBCreditBridge.json`: `whaleVault()`, `deployedForLock(lockId)`, `ltvBps()`, `onLock(lockId, faceETH)`, `onUnlock(lockId)`. The required face is `deployedForLock` covered at the bridge's own `ltvBps`. | `testCreditBridgeIsVerifiedAndSetOnce`, `testUnlockRefusedWhileDebtOutstanding`, `testRevalueRefusedBelowBridgeRequirement`, `testWhaleVaultOutstandingDebtAndRequiredFaceViews` |
| Implement and test meaningful bridge callbacks | `EWBCreditBridge.onLock` now reverts unless the caller is the wired vault, reads `getLock` back and requires an active lock with tokens and the same face, then records `callbackFaceETH` and emits `VaultLockNotified`; `onUnlock` refuses a caller other than the vault and any outstanding USDC, requires the lock still active on the vault, clears `callbackFaceETH` and emits `VaultUnlockNotified`. The vault reverts its own call if either callback fails. | `testVaultCallbacksAreMeaningful`, `testBridgeFailuresAreSurfacedNotSwallowed` |
| Enforce individual WETH backing before each right is bound | The vault no longer records a right without its own WETH: the account must already exist (no auto-create), be bound, and `WETH.balanceOf(account)` must cover that right's own face (22 / 315 / 315) at `bindRight` and `lockMintingRights`, else `BackingShort`. Another account's WETH never counts. | `testBindingRequiresEachRightsOwnWeth`, `testVaultRequiresTheDeployedAccount`, `testBackingIsReadPerAccountAndNotDeployedIsNotZero`, `testThreeRightBackingIsSummedOnlyWhenAllConfirmed`, `testForkThreeRightsInERC6551EndToEnd` |

Still outstanding and requiring a deployment (not source): deploy and verify
the ERC-6551 implementation; deploy and verify the fresh vault and its
configuration; reserve, tier, open accounts, fund WETH and bind the three
rights for the agreed existing-token allocation (4283 → 22 ETH, 5919 and 6037 →
315 ETH each, 6234 spare; reserve-first route in `DEV-PIN.md`); verify each
account's backing, transaction hashes and receipts. Status remains **HOLD**.

## 3c. Adviser integration review — fixed in source

| Adviser finding | Fix | Test / evidence |
| --- | --- | --- |
| Critical: the bridge called the old single-floor oracle interface (`getFloorPriceETH`, `useManualFloor`, `manualFloorSetAt`, `manualFloorMaxAge`), which the fresh oracle does not implement; `finance()` would revert. | `EWBCreditBridge` recognises the fresh tiered oracle by `TIER_COUNT()`, reads each token's assigned tier from the vault (`tokenTiers(tokenId)`), that tier's floor from the fresh oracle (`getTierFloorETH(tier)`), and each token's face from `vault.calculateFaceValue([tokenId])` within ±5% of that own floor. A stale or missing tier floor reverts `Unavailable()` (bubbled from the oracle). The old single-floor path is kept only for an oracle without `TIER_COUNT()`. | `testFinanceTier0Reads315FloorMovesUsdcAndRecordsLoan`, `testFinanceTier1Reads22FloorAndEnforcesLtv`, `testFinanceRevertsOnStaleTierFloor`, `testFinanceRevertsOnMissingTierFloor`, `testFinanceRevertsWithAnOracleMissingBothInterfaces` |
| End-to-end tests with the real contracts, not mocks. | `test/EWBFinanceIntegration.t.sol`: real `EWBFloorOracleFresh`, `EWBWhaleVaultFresh`, `EWBCreditBridge`, `EWBTokenBoundAccount`; mocked only collection, registry, WETH, USDC, feed. | `testFinanceRefusesSecondOpenLoanAndAllowsNextRoundAfterRepay`, `testSeparateLocksFinancedSeparatelyAndUnlockGuarded`, `testOwnerPermissionsOnTheRealStack`; 8/8 passed in job `156308227371` |
| No executable deployment script. | `script/DeployFresh.s.sol`: deploys the four in order from the administrator, checks chain id 1 and sender, sets tier floors 0 = 315 / 1 = 22 ETH, wires bridge→vault/oracle/USDC/funding/LTV/cap/term and `vault.setCreditBridge(bridge)`. | Dry run succeeded in preflight job `156308227670` (no key, no transaction); simulated addresses recorded in `DEPLOYMENT-MANIFEST.md` §7 |
| Refresh gas estimate and hashes. | Re-run at block 26673041: total 8,146,332 gas for the four creations (shortfall 0.000381505 ETH); script dry run estimates 11,196,269 gas and 0.001585964849802648 ETH; new `EWBCreditBridge` bytecode `ed107479…706e1` (13,649 bytes). | Preflight job `156308227670` |

## 4. What is still required before anything is signed (R6)

1. **Deploy the fresh contracts** (not done here, no sender or key involved):
   - `EWBTokenBoundAccount` — record its deployed address, code and
     verification; the old predicted `0xCe3f…f0FC` is not deployed.
   - `EWBFloorOracleFresh(ethUsdFeed)` — record the Chainlink ETH/USD feed
     used, its decimals and the per-tier floors set.
   - `EWBWhaleVaultFresh(oracle, implementation)` — check `owner()` is
     `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` and the tier table is
     empty (`tiersLocked() == false`).
   - The credit bridge, and then `setCreditBridge(bridge)` only after reading
     `bridge.whaleVault() == vault`.
2. **Set and record the tier floors:** EPIC 315 ETH, SUPER_RARE 22 ETH (and
   RARE 10 / STANDARD 1 if those tiers are used), read back their `setAt`
   and freshness (`manualFloorMaxAge` 7 days).
3. **Use the three agreed existing wallet tokens** (verified at block 26673284,
   preflight job `156324420200`): 4283 (22 ETH, tier 1), 5919 and 6037 (315 ETH
   each, tier 0); 6234 spare. No mint is needed for this allocation. Follow the
   reserve-first controlling procedure in `DEV-PIN.md`: re-read `ownerOf`,
   `reserveRight` ×3 (tier 1 and tier 0 ×2), open and fund each canonical
   ERC-6551 account with its own WETH, `setTokenTiers([4283,5919,6037],
   [1,0,0])`, `bindRight` once per reservation, then verify three lock IDs and
   652 face. If fresh tokens are ever chosen instead, mint them with the
   collection owner's cooperation, read the actual IDs from `Mint` events,
   confirm none is 636 or 640, and confirm `ownerOf` is the admin wallet.
4. **Verify** `totalLockedFaceETH()` is 652 ETH, each account's `token()`
   binding, three separate WETH balances and three lock records; keep 4283,
   5919 and 6037 in the administrator wallet (the collection does not enforce
   the vault lock on transfer).
5. **Deploy `EWBBackingVerifier`** and fund each ERC-6551 account with its own
   WETH (22 / 315 / 315) after its code exists; read back `readThree` —
   all three `Backed`, total 652 WETH, accounts distinct. Any "Not deployed"
   is not backing.
6. **Collection-owner cooperation** stays separate from the admin wallet: the
   collection owner is `0xCbe253E5363C13bff96974BDA6fA0cc25D949696`;
   `setPaused`/airdrop are theirs. The collection does not enforce the vault's
   lock, so a lock-before-mint claim needs the pause or a named minter.
7. **Review on Etherscan** each exact transaction (target, function, arguments,
   value, chain ID 1, nonce, gas) before signing; no private key or seed
   phrase is shared, and status stays **HOLD** until then.

Acceptance gates on record:

- Full Forge suite passes on the reviewed code commit (passed on `7358c5b`,
  105/105, job `156290551720`, fork block 26672777; earlier `32b0fb6`,
  102/102, job `156279800775`, fork block 26672620; `5fa3876`, 101/101, job
  `156278085060`, fork block 26672596).
- Exact deployed bytecode and source match the reviewed commits.
- Fresh vault constructor parameters and administrator roles verified on chain.
- Oracle floor values and freshness verified on chain, with valuation evidence
  recorded beside the setter transaction.
- Credit bridge back-pointer and callbacks verified on chain.
- ERC-6551 implementation deployed and verified; all three accounts
  independently verified.
- WETH backing independently confirmed: 22 + 315 + 315.
- Collection mint and binding sequence proven safe.
- Final Etherscan calldata independently reviewed.
- The agreed 22 / 315 / 315 configuration stays unchanged; no gate is
  bypassed to obtain a green deployment.
