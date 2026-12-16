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

So two families of risk are separated here:

- **Part A — minting-rights control and USDC credit**: risks that affect the
  restricted rights, the vault's lock records, the credit route and any Circle
  USDC credit facility built on them.
- **Part B — the separate ERC-6551 ETH ring-fence**: risks confined to
  `EWBRingFence6551` and the ETH recorded against its own locks. Its recorded
  630 ETH face is not cash collateral, ETH reserves or funds available to
  Circle, and nothing in Part B is Circle's recovery.

A fix in Part B does not unlock Part A, and a Part B issue must not be read as a
risk to the USDC credit facility. Release remains blocked while any Part A
blocking item stands.

## 2. Part A — minting-rights control and USDC credit risks

| # | Risk | What the record says | Recommended fix | Acceptance criteria |
| --- | --- | --- | --- | --- |
| A-1 | **Unlocking frees the rights while the credit stands** | Deployed `EWBWhaleVault` `0x7048…` `unlockMintingRights` does not read the bridge's `deployedForLock`; `onUnlock` is in an empty `catch {}`; nothing is handed back (`EWB-Deployed-Vault-Source-Findings.md` R-1, HIGH) | Refuse the unlock while the bridge records credit for that lock, and make the WETH return one transaction with the release | A lock with credit outstanding refuses `unlockMintingRights`; after full repayment the unlock succeeds and the bridge reads 0 for that lock in the same transaction |
| A-2 | **A face can be restated to 1 wei while credit stands** | `revalueLock` checks only `active` and `newFaceETH > 0`; no bridge read, no LTV, no floor; owner can restate 630 ETH to 1 wei (R-2, HIGH) | Refuse a face below `deployedForLock(lockId) / ltvBps`, and emit the old and new face | A revalue below the credit's required face reverts; at or above it passes; `LockRevalued` carries old and new |
| A-3 | **Tier numbering disagrees between the deployed vault and the prototype** | Deployed ids are STANDARD 3, RARE 2, EPIC 0, SUPER RARE 1; the prototype uses 1–4; `setTokenTiers` validates no tier range and prices out-of-range as STANDARD (R-3, MEDIUM) | One tier table, validated on write, and the prototype changed to the deployed numbering (or the reverse) before any script runs | `setTokenTiers` rejects an out-of-range tier; a standard token booked by any project script reads STANDARD (id 3), never SUPER RARE |
| A-4 | **A lock can be created with no expiry at all** | `expiresAt == 0` is accepted in the deployed vault and means never expired; the prototype rejects it (R-4, MEDIUM) | An expiry is mandatory, and a loan is only drawn against a lock that outlives its term | `lockMintingRights` with `expiresAt == 0` reverts; a lock shorter than the loan term is refused for that draw |
| A-5 | **The delta vault can be set to zero, and the tier ladder is one-way** | `setDeltaVault` has no zero check; `lockTiers` is irreversible; `getLockFaceValueUSD` requires an active lock while the ETH getter does not (R-5, LOW) | Zero check on `setDeltaVault`; document the one-way ladder; make both face getters agree | `setDeltaVault(0)` reverts; one reader calling both face getters gets the same lock's answer |
| A-6 | **The credit route is dead at both ends** | `EWBWhaleVault.creditBridge()` reads `0x6EF4…9D41` (Sourcify 404, no source, no ABI); the verified bridge `0xb414…BA57` returns `whaleVault()` `0x2E4C…2738D`, not the whale vault; `setCreditBridge` has no `whaleVault()` round-trip (R-6, and `EWB-WhaleVaultV2-Audit.md`) | Bind a bridge only if its `whaleVault()` is the vault and its `onLock` is `onlyWhaleVault`; a new bridge whose constructor argument is the vault | A candidate with no readable `whaleVault()` is refused `BridgeNotReadable`; one whose `whaleVault()` differs is refused; only a matching bridge binds |
| A-7 | **The draw reverts before credit is reached** | `EWBMintingRightsVault.borrowUSDC` passes `onBehalfOf = address(this)` and gates `TokenNotLocked` against `whaleVault()` (whose `lockCount()` reads 0); both EWB accounts read collateral 0 on Aave; all six `borrowAllowance` rows read 0 (`EWB-Lock-Adapter` `docs/EWB-Aave-Funnel-Four-Gates.md`) | Collateral on the account named as `onBehalfOf`, then a delegation from that account, then the draw; nothing drawn without both | On a fork, a draw with collateral on the borrowing account and a delegation opens USDC debt; with either missing it reverts at Aave's own check |
| A-8 | **The vault's 1.5 health floor does not guard the draw** | `MIN_HEALTH_FACTOR` 1.5e18 is checked before and after the Pool call, but with zero collateral the health factor is at its maximum, so the floor passes against a position that does not exist (`EWB-Lock-Adapter` `docs/EWB-Delegatee-Gates-Setup.md` gate 3) | Treat the floor as a veto only when a position exists, and rely on A-7's collateral gate for the rest | A draw with collateral 0 is refused before the Pool call; with collateral in place the 1.5 floor is enforced after the call |
| A-9 | **No USDC credit terms, repayment or default is enforced at the deployed vault** | No deployed function records a USDC debt, a term, a repay or a default; the 12-month term, interest and default rules exist only in the repository prototype `EWBLendPool` (`docs/EWB-Repayment-Terms.md`) | The terms exist at the contract that carries the debt, with partial repayment and interest before principal | A draw books a due date; a partial repayment reduces interest first; a default is only flagged past the due date with something owed |
| A-10 | **The LTV ladder does not rise with rarity** | `LTV_SUPER_RARE` 2500 bps sits below `LTV_EPIC` 3000 bps, and both credit bridges report `ltvBps()` 3000 (`EWB-WhaleVaultV2-Audit.md`, `abi/README.md`) | One ladder, decided and recorded, with the prototype and the deployed contracts agreeing | The ladder assigned to each tier matches at every contract a script reads |
| A-11 | **The oracle the face is priced from can be stale or unset** | `getTWAPFloorExternal()` reverts `Pool not set` (`ewbPool()` is the zero address); the manual floor can go stale (`Manual floor price is stale`); the oracle `0x5A82…` reads `getFloorPriceETH()` unavailable today | A fresh, answered floor with a defined maximum age before any face is read; a read that fails is `unavailable`, never a zero | A lock or revalue against a stale or unanswered floor reverts; an oracle failure leaves the last good face untouched and is reported |
| A-12 | **Tokens 636 and 640 are excluded by this project, not by the deployed code** | The exclusion (`FROZEN_TOKEN_1/2`, `FrozenLock`, `FrozenToken`) is in this branch's scripts and contracts only; the deployed contracts enforce no such exclusion (`EWB-Lock-Adapter` `docs/EWB-636-640-Ownership-And-Eligibility.md`, F-08) | Enforce the exclusion in the deployed contracts, or state plainly that it is a project rule and fence the two IDs in every script | A lock, revalue or unlock on 636 or 640 reverts at the contract it is called on; the pair cannot enter any script or payload |

## 3. Part B — the separate ERC-6551 ETH ring-fence only

These findings are in `contracts/EWBRingFence6551.sol` and `contracts/EWBTokenBoundAccount.sol`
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

## 4. What this assessment does not claim

- It does not establish that the face value is borrowable, that Circle has
  received ETH, or that USDC has been issued. Actual ETH backing, deployed
  operation, Circle authorisation and available borrowing capacity remain separate
  verification requirements.
- It does not run `forge build`, a test, a fuzz run or a formal verification; no
  shell is available here.
- It does not approve a deployment. Release remains blocked.
