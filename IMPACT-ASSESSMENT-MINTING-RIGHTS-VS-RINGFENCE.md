# Impact assessment: minting-rights / USDC credit, kept apart from the ETH ring-fence

Prepared 2026-12-15 from the repository as committed. Static source review only:
no code was deployed or called, and no build, test, fuzz run or formal verification
was performed. Every value below is a read already recorded in this repository or in
`EWB-Lock-Adapter`, not a new one.

## 1. The primary collateral mechanism, stated first

The primary collateral is **restricted NFT minting rights supporting a proposed
USDC credit facility** — not deposited ETH. The 630 ETH is an ETH-denominated
recorded face value supported by those locked minting rights, distinct from ETH
actually deposited (`MINTING-RIGHTS-FACE.md`).

Two families of risk are separated here:

- **Part A — minting-rights control and USDC credit**: risks that affect the
  restricted rights, the vault's lock records, the credit route and any Circle
  USDC credit facility built on them.
- **Part B — the separate ERC-6551 ETH ring-fence**: risks confined to
  `EWBRingFence6551` and the ETH recorded against its own locks. Its recorded
  630 ETH face is not cash collateral, ETH reserves or funds available to
  Circle, and nothing in Part B is Circle's recovery.

A fix in Part B does not unlock Part A, and a Part B issue must not be read as a
risk to the USDC credit facility. Release remains blocked while any Part A tier
stands.

## 2. Part A, in four release-blocking tiers

Ordered from irreversible solvency and custody flaws down to parameter and routing
mismatches. Fix in this order.

| Tier | Release order | Items |
| --- | --- | --- |
| 1 — Critical: solvency, custody and on-chain guardrails | fix first | A-1, A-2, A-3, A-4 |
| 2 — High: missing credit terms and broken execution path | fix second | A-5, A-6, A-7 |
| 3 — Medium: pricing, LTV and lock lifecycle accounting | fix third | A-8, A-9, A-10 |
| 4 — Low / structural: state alignment and tier consistency | fix last before sign-off | A-11, A-12 |

## 3. Tier 1 — Critical: solvency, custody and on-chain guardrails

| # | Risk | What the record says | Recommended fix | Acceptance criteria |
| --- | --- | --- | --- | --- |
| A-1 | **Unlock frees the rights while credit stands** | Deployed `EWBWhaleVault` `0x7048…` `unlockMintingRights` does not read the bridge's `deployedForLock`; `onUnlock` is in an empty `catch {}`; nothing is handed back (`EWB-Source-Findings.md` R-1, HIGH) | Enforce a hard on-chain credit-zero check before an unlock call succeeds, and make the WETH return one transaction with the release | A lock with USDC credit outstanding refuses `unlockMintingRights`; after full repayment the unlock succeeds and the bridge reads 0 for that lock in the same transaction |
| A-2 | **Tokens 636 and 640 are excluded only in scripts, not in the deployed code** | `FROZEN_TOKEN_1/2`, `FrozenLock` and `FrozenToken` exist only in this branch's contracts and scripts; the deployed contracts enforce no such exclusion (`EWB-636-640-Ownership-And-Eligibility.md`, F-08) | Register the exclusion as an immutable in the deployed validation logic — non-proxy, immutable — so 636 and 640 cannot be called directly either | A lock, revalue or unlock on 636 or 640 reverts at the contract it is called on; the pair cannot enter any script, payload or dashboard row |
| A-3 | **The 1.5 floor passes against no position** | `MIN_HEALTH_FACTOR` 1.5e18 is checked before and after the Pool call, but with zero collateral the health factor is at its maximum, so the floor passes against a position that does not exist (`EWB-Delegatee-Gates-Setup.md` gate 3) | Require active, non-zero position state before the floor is evaluated, or passed | A draw with collateral 0 is refused before the Pool call; with collateral in place the 1.5 floor is enforced after the call |
| A-4 | **The face can be restated to 1 wei** | `revalueLock` checks only `active` and `newFaceETH > 0`; no bridge read, no LTV, no floor; the owner can restate a 630 ETH face to 1 wei (R-2, HIGH) | Enforce a strict minimum face and prohibit any downward restatement while a lock or credit record is active; at minimum refuse below `deployedForLock / ltvBps` | A revalue below the credit's required face, or any downward restatement while credit is open, reverts; `LockRevalued` carries the old and the new face |

## 4. Tier 2 — High: missing credit terms and broken execution path

| # | Risk | What the record says | Recommended fix | Acceptance criteria |
| --- | --- | --- | --- | --- |
| A-5 | **No USDC terms or default at the deployed vault** | No deployed function records a USDC debt, a term, a repay or a default; the 12-month term, interest and default rules exist only in the repository prototype `EWBLendPool` (`EWB-Repayment-Terms.md`) | Define the exact USDC credit terms, the cap and the default state transitions in the non-upgradeable vault and bridge layer | A draw books a due date; partial repayment pays interest first; default is only flagged past the due date with something owed. The cap in this project is **10,000 USDC** (`EWBSignOnlyUSDC.VALUE = 10000000000`, one base unit more reverts); the earlier fork-verified delegation was **5,000 USDC**; 855.162 USDC is an older quote, not the cap, and must not be used |
| A-6 | **The credit route is dead at both ends** | `EWBWhaleVault.creditBridge()` reads `0x6EF4…9D41`, a live contract with code but no verified source or ABI (Sourcify 404); the verified bridge `0xb414…BA57` is absent from its runtime code, and returns `whaleVault()` `0x2E4C…2738D`, not the whale vault; `setCreditBridge` has no `whaleVault()` round-trip | Re-point and wire the credit route at verified, live Mainnet addresses on both ends: a bridge whose `whaleVault()` is the vault and whose `onLock` is `onlyWhaleVault`, bound only after that check | A candidate with no readable `whaleVault()` is refused `BridgeNotReadable`; one whose `whaleVault()` differs is refused `BridgeNotPointingHere`; only a matching bridge binds, and a fork run shows `onLock` reaching the vault |
| A-7 | **The draw reverts before credit is reached** | `EWBMintingRightsVault.borrowUSDC` passes `onBehalfOf = address(this)` and gates `TokenNotLocked` against `whaleVault()` (whose `lockCount()` reads 0 on the verified record); both EWB accounts read collateral 0 on Aave; all six `borrowAllowance` rows read 0 (`EWB-Aave-Funnel-Four-Gates.md`) | Wire the draw path to read valid lock-derived collateral and an active delegatee allowance before attempting drawdown: collateral on the account named as `onBehalfOf`, then a delegation from that account, then the draw | On a fork, a draw with collateral on the borrowing account and a delegation opens USDC debt; with either missing it reverts at Aave's own check |

## 5. Tier 3 — Medium: pricing, LTV and lock lifecycle accounting

| # | Risk | What the record says | Recommended fix | Acceptance criteria |
| --- | --- | --- | --- | --- |
| A-8 | **The oracle can be stale or unset** | `getTWAPFloorExternal()` reverts `Pool not set` (`ewbPool()` is the zero address); the manual floor can go stale (`Manual floor price is stale`); the oracle `0x5A82…` reads `getFloorPriceETH()` unavailable today | Bind a verified, non-stale oracle with a strict freshness heartbeat, and a read that fails stays `unavailable`, never a zero | A lock or revalue against a stale or unanswered floor reverts; an oracle failure leaves the last good face untouched and is reported |
| A-9 | **The LTV ladder does not rise with rarity** | `LTV_SUPER_RARE` 2500 bps sits below `LTV_EPIC` 3000 bps, and both credit bridges report `ltvBps()` 3000 (`EWB-WhaleVaultV2-Audit.md`, `abi/README.md`) | Align the ladder with the verified oracle valuation and the target delegatee cap; one ladder, decided and recorded, agreeing at every contract | The ladder assigned to each tier matches at every contract a script reads |
| A-10 | **A lock can be created with no expiry** | `expiresAt == 0` is accepted in the deployed vault and means never expired; the prototype rejects it (R-4, MEDIUM) | Require an explicit, non-zero expiry on lock creation and validation, and a loan is drawn only against a lock that outlives its term | `lockMintingRights` with `expiresAt == 0` reverts; a lock shorter than the loan term is refused for that draw |

## 6. Tier 4 — Low / structural: state alignment and tier consistency

| # | Risk | What the record says | Recommended fix | Acceptance criteria |
| --- | --- | --- | --- | --- |
| A-11 | **The delta vault can be set to zero, and the tier ladder is one-way** | `setDeltaVault` has no zero check; `lockTiers` is irreversible; `getLockFaceValueUSD` requires an active lock while the ETH getter does not (R-5, LOW) | Zero check on `setDeltaVault`; align delta-vault accounting with the intended state transitions, or remove dead one-way ladder paths; make both face getters agree | `setDeltaVault(0)` reverts; one reader calling both face getters gets the same lock's answer |
| A-12 | **The tier numbering disagrees between the deployed vault and the prototype** | Deployed ids are STANDARD 3, RARE 2, EPIC 0, SUPER RARE 1; the prototype uses 1–4; `setTokenTiers` validates no tier range and prices out-of-range as STANDARD (R-3, MEDIUM) | Standardise the tier enum on the deployed numbering across the vault, adapter and read-only dashboard interfaces, with the write validated | `setTokenTiers` rejects an out-of-range tier; a standard token booked by any project script reads STANDARD (id 3), never SUPER RARE |

## 7. Recommended release sequence

1. **Tier 1 and Tier 3 invariants in the immutable Solidity contracts**: the
   unlock debt guard, the 636/640 on-chain exclusion, a non-zero 1.5 floor, the
   face floor, the expiry, the oracle heartbeat, the LTV ladder and the tier ids —
   verified by pinned Mainnet fork tests.
2. **Wire Tier 2 and Tier 4**: the live credit route replacing `0x6EF4…`, the
   USDC terms and default rules, the non-zero delegation and collateral path, and
   the delta-vault and tier alignment.
3. **Final gate**: re-run the Etherscan source and selector verification, and
   simulate one approve and drawdown cycle on a Mainnet fork before signing via
   the Ballet wallet.

Nothing in this sequence has been run here: the fork suites record 0 executed
(`MAINNET_RPC_URL` and `FORK_BLOCK_NUMBER` are not set), Etherscan verification
is not claimed, and Actions is refusing to start jobs on the account (billing). The
Ballet wallet is `0xc82A…46cf` and signing is the owner's, in their own wallet:
this assessment signs, approves, supplies or borrows nothing.

## 8. Does Circle require minting-rights backing, or is it liquidity?

The repository does not answer this, and nothing here should be read as Circle's
requirement. What can be said from the record:

- Circle's identity as the **intended** USDC lender is the project owner's
  statement; no Circle document, authorisation or agreement is in the repository.
- The supplied ABI does not establish that Circle has authorised anything, has
  received ETH, that USDC has been issued, or that the recorded face value is
  immediately borrowable. Circle authorisation remains a separate verification
  requirement, and a Circle address must not be assumed authorised without
  independent verification.
- The contracts hold **no USDC liquidity** to lend against: the wallet's USDC
  balance reads 1.324975, and no EWB account holds collateral or USDC. USDC
  liquidity would be Aave's own reserve (the earlier read shows spare USDC there),
  not this fence and not the recorded 630 ETH face.
- So the recorded mechanism is **minting-rights backing for a proposed USDC credit
  facility**, not "liquidity against liquidity". Whether Circle would require
  minting-rights collateral, cash liquidity, or something else is a commercial
  question for Circle, outside this repository, and must be decided with Circle
  before any deployment.

## 9. Part B — the separate ERC-6551 ETH ring-fence only

Findings in `contracts/EWBRingFence6551.sol` and `contracts/EWBTokenBoundAccount.sol`
as committed (`AUDIT-6551.md`). They concern only the ETH recorded against that
fence's own locks. They are not Circle's recovery and not the USDC credit facility.

| # | Risk | Recommended fix | Acceptance criteria |
| --- | --- | --- | --- |
| B-H-1 | `seize` sets a flag; `withdrawLock` and `release` then revert `LienIsSeized`; nothing pays a recovery recipient and nothing restores the holder's rights | An explicitly authorised seizure-and-settlement path to a verified, configured recipient (Circle only with an independently verified authorisation), atomic accounting; or a defined expiry and recovery process | A seizure past expiry moves the ETH once to the configured recipient and updates the accounting in the same transaction; no seizure can pay an unverified address |
| B-H-2 | `release` reduces `lockedFaceETH` and marks released but sends nothing, stranding the ETH | Do not reduce `lockedFaceETH` in `release` unless the ETH leaves, or make it transfer as `withdrawLock` does | After a release, either the ETH has left or `lockedFaceETH` is unchanged; `unbackedETH()` is 0 and the contract's balance equals its recorded face |
| B-H-3 | `withdrawLock` gates on `_ownerOf`, which returns `address(0)` on a failed staticcall, so the lock can become unreachable | Store the holder at `lock`, or treat an unreadable `ownerOf` as a revert | With the token contract reverting, the holder can still withdraw the lock's ETH |
| B-H-4 | ETH forced in outside `receive()` is paid by `withdrawLock` to the next holder | Track accounted ETH apart from the raw balance; pay only recorded backing | After a `selfdestruct` into the fence, `withdrawLock` pays only the recorded face and `unbackedETH()` reports the forced ETH; `receive()` is not bricked |
| B-M-1 | No reentrancy guard and all gas forwarded | `nonReentrant`, or a pull pattern | A contract holder reentering during `withdrawLock` cannot enter another lock |
| B-M-2 | Any `(tokenContract, tokenId)` can be recorded | Check the token's `ownerOf` or ERC-721 support at `lock` | A lock of a non-ERC-721 pair reverts |
| B-M-3 | A released lock can never be locked again | State it as deliberate, or allow a fresh lock | The intended behaviour is tested and documented |
| B-L-1 to B-L-4 | Unused ERC-165 answer; `execute` to self with wrapping `state`; a contract holder accepted without ERC-1271; a directly deployed implementation reads zeros | Small, listed in `AUDIT-6551.md` | Each has its own test before release |

## 10. What this assessment does not claim

- It does not establish Circle's requirement, that the face value is borrowable,
  that Circle has received ETH, or that USDC has been issued. Actual ETH backing,
  deployed operation, Circle authorisation and available borrowing capacity remain
  separate verification requirements.
- It does not run `forge build`, a test, a fuzz run or a formal verification; no
  shell is available here.
- It does not approve a deployment. Release remains blocked.
