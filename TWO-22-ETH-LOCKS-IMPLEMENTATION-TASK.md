# EWB — Prepare, Deploy, Test and Execute Two 22 ETH Locks (44 ETH Total)

Consolidated implementation task. Read-only preparation: nothing signed, sent,
transferred or moved. Reads from `https://ethereum-rpc.publicnode.com` at blocks
`26666885`–`26666904` (2026-12-19). Companion to `44-ETH-TWO-LOCK-PLAN.md`
(prepared calldata and the read table) and `48-ETH-LOCK-ASSESSMENT.md`.

## 0. Target and the one boundary

- **Lock 1: 22 ETH against token ID 636.**
- **Lock 2: 22 ETH against token ID 640.**
- Two **independent** locks (two lock IDs), not one combined 44 ETH lock.
- The recorded face would be 2 × 22 ETH = **44 ETH** — if the tier floor of each
  token is 22 ETH at lock time. `lockMintingRights` is **non-payable**: it takes
  value 0 and records a face; the verified vault holds no ETH. If 22 ETH is also
  to be held in custody, a custody contract (today only the undeployed
  ERC-6551 ring-fence) has to receive it separately.
- **Boundary: no ETH is transferred and nothing is signed until the developer
  has supplied the verified contract addresses and the two exact transaction
  payloads, and the owner has approved them** (§4, §6). The V2 clone's 630 ETH
  face records are records, not proof of deposited ETH.

## 1. Confirm the lock arrangement (before anything is deployed or signed)

| Item | Read / answer | Status |
| --- | --- | --- |
| Two independent locks | two `lockMintingRights(uint256[] tokenIds, string purpose, uint256 expiresAt)` calls, each with one token ID, return two lock IDs | not possible at block 26666904 — see §2.1 |
| 636 secures 22 ETH | the face is the token's tier floor. Verified vault: tier 0, assigned false, tiers frozen — its 22 ETH tier (value 1) cannot be set. Clone: tier 0 = 315 ETH; its 22 ETH tier is value 2, not set | not in place |
| 640 secures 22 ETH | same: verified tier 0, assigned false, frozen; clone tier 0 = 315 ETH, its 22 ETH tier (value 2) not set | not in place |
| Who is entitled to withdraw | verified vault `0x7048…`: `unlockMintingRights(lockId)` and `revalueLock(...)` are `onlyOwner` = `0xc82A…46cf`; the token holder has no call; the NFT is not moved (ownerOf stays `0xc82A…`); the vault holds 0 ETH. Undeployed fence: `withdrawLock` is the stored holder's, paid to the lock's ERC-6551 account; `release` is the owner's | read; fence unverified |
| Lock duration and release | `expiresAt` per lock: any future time or 0 (no expiry, R-4); expiry moves no NFT and no ETH; `unlockMintingRights` checks only `lock.active` — no debt check, returns no WETH (R-1, S-9); `revalueLock` can restate the face (R-2) | read |
| Seizure rights | none on either `EWBWhaleVault`; `seize` / `settleSeizure` exist only in the undeployed ERC-6551 ring-fence (owner-only; `withdrawLock` and `release` revert while seized) | no seizure attaches today |

## 2. Developer: inspect and prepare the contracts

### 2.1 Which contract is intended to hold the ETH, and can the verified vault lock?

Verified `EWBWhaleVault` `0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529`
(Sourcify 51382923), read at block 26666885–26666900:

| Read | Value |
| --- | --- |
| `owner()` | `0xc82A59594560A3010F336ebe2e9CC4794DCD46CF` |
| `lockCount()` / `totalLockedFaceETH()` | 0 / 0 (`getVaultStats` 0, 0, 0) |
| `paused()` | false |
| `tiersLocked()` | **true — the tiers are frozen, irreversibly** |
| `tokenTiers(636)` / `(640)` | tier 0, **assigned false** / tier 0, **assigned false** |
| `tokenIdLocked(636)` / `(640)` | false / false |
| `calculateFaceValue([636])` / `([640])` | revert `TierNotAssigned(636)` / `(640)` |
| `calculateFaceValue([1])` | 1 ETH (token 1 is tier 8) |
| `lockMintingRights([636], …)` from the owner | reverts `TierNotAssigned(636)` |
| `lockMintingRights([640], …)` from the owner | reverts `TierNotAssigned(640)` |
| `lockMintingRights([1], …)` from the owner | reverts `"MEV: price deviation >5%"` (the oracle check) |
| Tier floors / LTV (read) | STANDARD 1, RARE 10, EPIC 315, SUPER_RARE 22 ETH; LTV 800 / 1,500 / 3,000 / 2,500 bps; PRECISION 10,000 |

**So the verified vault cannot record either lock at this block**: 636 and 640
hold tier 0 with `assigned` false, the tiers are frozen (`tiersLocked` true),
and even a tiered token (1: tier 8, assigned true, 1 ETH) reverts
`"MEV: price deviation >5%"` from the oracle check.

Resolved by reads (block 26666930–26666934):

- **Tier floors**: tier 0 → 315 ETH; tier 1 → **22 ETH on the verified vault**
  (**10 ETH on the clone**); tier 2 → 10 ETH on the verified vault (**22 ETH on
  the clone**); tier 3 or any other → 1 ETH. The verified vault's 22 ETH tier is
  value 1; the clone's is value 2.
- **`tokenTiers` returns `(tier, assigned)`**: 636 and 640 are unassigned on the
  verified vault; assigned tier 0 (315 ETH each) on the clone.
- **The deviation revert**: the vault checks the batch's average floor against
  the oracle floor within `SNAPSHOT_MAX_DEV_BPS` (500, ±5%) — token 1's 1 ETH
  against 4.29 ETH is 76.7%. A 22 ETH batch needs the oracle floor within 5%
  of 22 ETH at lock time.
- **Oracle (block 26666930)**: owner `0xc82A…`; useManualFloor true;
  manualFloorETH 4.29 ETH set at 1797585323 (max age 604800 s, fresh);
  MANUAL_FLOOR_MAX_DEVIATION_BPS 500; chainlinkMaxAge 3600; ETH/USD feed
  `0x5f4ec3df9cbd43714fe2740f5e3616155c5b8419` answers 1,542.83690567 USD,
  updated 1797710699 (2,916 s before the block timestamp — fresh against
  3,600 s); `ewbPool()` 0 → `getTWAPFloorExternal()` reverts "Pool not set";
  `pendingPool` `0x86cafd03d427681ce9b6854392bdb13d7290897f` queued at
  1796644355 with the 172,800 s timelock already elapsed (`executePool()` is
  the owner's).

### 2.2 Is a new deployment required, or can the verified vault be used?

- **Verified vault**: needs the frozen tier problem and the oracle deviation
  resolved by the owner (tiers are irreversible; tier 0 for 636/640, no 22 ETH
  tier). Nothing in this repository can change either.
- **New deployment**: yes, if a fresh vault is to carry 22 ETH tiers on 636/640.
  Note the prototype `EWB-Lock-Adapter/contracts/EWBWhaleVaultV2.sol` **freezes
  token IDs 636 and 640** (`FROZEN_TOKEN_1/2`, `FrozenToken`) — a deployment
  from it as it stands would refuse them; the revised source must lift that for
  this arrangement. It also calls `oracle.getETHUSDPrice()` /
  `getFloorPriceETH()` (today the oracle reverts "MEV: price deviation >5%"),
  and the prototype adds `transferOwnership` and the tier checks.
- **No bytecode is compiled in the repository** (no `out/`, no verified
  deployment) — build, test and verify are part of this task; the earlier
  go-live report's 27/27 fork tests are the prototype's, at block 26666644.

### 2.3 ETH custody, withdrawal and emergency recovery (as read today)

- Verified vault: **0 ETH**; a lock is a record, not custody; no ETH withdrawal
  or recovery function for a lock's ETH in its ABI; no `receive`.
- `EWBMintingRightsVault` `0x2E4C…2738D`: 0 ETH, 0 USDC; `borrowUSDC` and
  `emergencyWithdraw` move USDC to `BALLET_WALLET` `0xc82A…`; it holds no
  collateral; not an ETH custodian.
- `EWBCreditBridge` `0xb414…BA57`: 0 ETH; its immutable `whaleVault` is
  `0x2E4C…2738D`, not the whale vault; the whale vault's `creditBridge()` is
  `0x6EF4…9D41` (no verified source) → a lock credits no bridge. The **0.03 ETH**
  is in the other V2 credit bridge `0x4e66…4d58` (owner `0xc82A…`),
  recoverable by its owner's `emergencyWithdraw()` (docs; not simulated here).
- ERC-6551 ring-fence `EWBRingFence6551`: **not deployed** (optional; no
  address; the source has open findings H-1..H-4, M-1..M-3, L-1..L-4). Its source
  holds ETH only: `receive()` caps at `lockedFaceETH`, `withdrawLock` pays the
  lock's ERC-6551 account from the stored holder, `release`/`settleSeizure` are
  owner-only, seizure is a flag, forced ETH is excluded. **Not to be assumed to
  receive or protect the ETH until deployed, funded and verified.**
- ERC-6551 implementation `0xCe3f…f0FC` and accounts `0x58Ab…EbeF` (636) and
  `0xcd4f…DC0A` (640): **no code, nonce 0, 0 ETH** — not deployed; the registry
  `account(0xCe3f…, salt 0, chain 1, NFT 0x0c06…e3A4, 636/640)` reads match the
  predictions. `ownerOf(636)` = `ownerOf(640)` = `0xc82A…46cf` (block 26666748).

### 2.4 Resolve the unverified V2 clone's existing records

`EWBWhaleVaultV2` `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08` (unverified
source), read at block 26666885–26666900:

| Read | Value |
| --- | --- |
| `owner()` / `paused()` | `0xc82A…46cf` / false |
| `lockCount()` / `totalLockedFaceETH()` | **2** / 630 ETH (`getVaultStats` 2, 630 ETH, 971,987.25 USD) |
| `tiersLocked()` | false |
| `tokenTiers(636)` / `(640)` | 0 / 0 → `calculateFaceValue` **315 ETH each** |
| `tokenIdLocked(636)` / `(640)` | **true / true**; `tokenIdToLockId` = 2 for both |
| `getLock(1)` | ids [636, 640], 630 ETH face, active false, expiresAt `1823701916`, "WhaleVault Protocol Collateral Lock" |
| `getLock(2)` | ids [636, 640], 630 ETH face, active true, no expiry, "EWB-V2-Epic-Collateral" |
| ETH balance | 0 |
| `lockMintingRights([636], …)` from the owner | reverts `TokenIdAlreadyLocked(636)` |
| `lockMintingRights([640], …)` from the owner | reverts `TokenIdAlreadyLocked(640)` |

To reuse the clone: the owner must first `unlockMintingRights(2)` (onlyOwner),
then set tiers (tiersLocked false), then lock — the clone's 22 ETH tier is
value **2** (its floor branches: 0 → 315, 1 → 10, 2 → 22, any other → 1), but
its source is unverified and no test covers it. Its 630 ETH face is a record,
not deposited ETH.

### 2.5 Ownership, permissions, access control, reentrancy, accounting

- `ownerOf(636)` = `ownerOf(640)` = `0xc82A…46cf`; owner of both vaults and the
  oracle is `0xc82A…46cf`; the owner wallet holds 1.324975 USDC, 0 WETH,
  0.000193 ETH (block 26666904), nonce 685.
- Verified vault: `lockMintingRights`, `unlockMintingRights`, `revalueLock`,
  `setTokenTiers`, `lockTiers` are `onlyOwner`; `lockTiers` is irreversible
  (already true here); `revalueLock` is `nonReentrant` (verified 2026-12-11);
  `setCreditBridge` is single-assignment with no identity check (S-7); no
  ownership transfer (S-8); `unlockMintingRights` has no debt check and returns
  no WETH (R-1, S-9); `revalueLock` can restate the face (R-2); `expiresAt` 0
  accepted (R-4).
- Part A (minting-rights control and USDC credit) has four release-blocking
  tiers and Part B (the ERC-6551 ring-fence) has blocking findings: see
  `IMPACT-ASSESSMENT-MINTING-RIGHTS-VS-RINGFENCE.md` and `AUDIT-6551.md`.
- Deploy any missing contracts and verify their source: implementation, both
  ERC-6551 accounts, `EWBDrawdownDelegatee` (if the draw is wanted) and,
  optionally, the ring-fence — none is deployed today.

## 3. Test before signing (Mainnet fork, no broadcast)

The fork suite for this task is `test/ForkTwoLocks.t.sol` (read-only; it runs
when `FORK_RPC_URL` is set, and returns when it is empty): it asserts the
state reads and reverts in §2.1–2.5 at the pinned block, a fifth test
(`testForkTwo22EthLocksOnThePreparedVault`) forks the two locks as the owner
once the chosen vault is prepared — set `TWO_LOCK_VAULT` and the post-preparation
`FORK_BLOCK_NUMBER` — and a sixth, `testForkLock636And640For44Eth`, **forks the
two 22 ETH locks (44 ETH) on the deployed verified vault**: it writes the
verified 22 ETH tier (value 1, assigned true) to the `tokenTiers` mapping at
slot 8 (found by reading key 1: `0x0108`) and mocks `getFloorPriceETH` at
22 ETH, then the owner's two `lockMintingRights` calls must return two lock
IDs with 22 ETH each, lockCount 2, totalLockedFaceETH 44 ETH and the NFT still
in the owner wallet. Run at block 26666934; nothing is broadcast. Tests 1–4 and
6 return when `FORK_BLOCK_NUMBER` names another block.

- [ ] Fork test on the chosen vault at one pinned block: set the 22 ETH tier for
      636 and 640 (or confirm it) → `lockMintingRights([636], purpose, expiry)`
      and `lockMintingRights([640], purpose, expiry)` return two distinct lock
      IDs.
- [ ] Read back each: `getLock(id)` tokenIds **[636]** and **[640] only**,
      `faceETH` 22 ETH each, `isMintingRightLocked(636/640)` true,
      `tokenIdToLockId` = the new IDs, `lockCount` +2, `totalLockedFaceETH`
      +44 ETH, `getVaultStats`.
- [ ] Withdrawal and release: `unlockMintingRights(id)` by the owner succeeds;
      by the holder it reverts `NotOwner`; `revalueLock` works; if the fence is
      deployed: `withdrawLock` pays the ERC-6551 account (not the holder's EOA),
      `release` pays the same account, `seize` blocks withdrawal, `settleSeizure`
      pays the configured recipient once.
- [ ] No cross-release: lock 636 cannot pay or release lock 640's token; with
      two independent locks each has its own lock ID, token ID and (on the
      fence) its own ERC-6551 account; a released lock cannot be withdrawn
      again; `AlreadyReleased`, `TokenIdAlreadyLocked`, `TierNotAssigned`,
      `ExpiryInPast`, `NotOwner`, `TwiceLocked` cases are covered.
- [ ] Confirm the oracle path succeeds for the test block (today it reverts
      "MEV: price deviation >5%") and record that revert as a failing case.
- [ ] Record the fork block, every test name, pass/fail counts; the test is a
      simulation, no transaction is broadcast.

## 4. Signing package the developer must give before any signature

1. **Network and chain ID**: Ethereum Mainnet, chain ID 1.
2. **Verified contract addresses**: the vault that will record the locks, the
   oracle, the NFT, and any custody contract or deployment transaction hash
   (with source verification).
3. **Two decoded transaction details** (one per lock): `to`, function
   `lockMintingRights(uint256[],string,uint256)`, `tokenIds` [636] or [640],
   purpose, `expiresAt`, full calldata hex, nonce, `value`.
4. **22 ETH value for each transaction**: state plainly whether the 22 ETH is
   the recorded face (value 0) or a transfer into custody (e.g. ring-fence
   `receive()`) with the destination and a separate payload; no other value is
   assumed.
5. **Recipient and withdrawal permissions**: owner `0xc82A…` for unlock and
   revalue; for a fence, the stored holder and the ERC-6551 account that is paid,
   and the configured seizure recipient.
6. **Gas estimate and expected post-transaction balances**: `eth_estimateGas`
   for each exact payload, gas price and fee; expected owner ETH (0.000193 now,
   less gas), USDC 1.324975, WETH 0; vault ETH balances (verified vault 0, V2
   bridge 0.03); expected new `lockCount` and `totalLockedFaceETH`.
7. **The owner signs only after every item above matches the agreed
   arrangement.**

## 5. Verify completion after signing

- [ ] Both transactions: receipt status success, block number, hash, and the
      `MintingRightsLocked(lockId, tokenIds, faceETH, faceUSD, purpose,
      expiresAt)` logs.
- [ ] Read back at a pinned block: `lockCount` 2 (or +2), the two `getLock`
      rows each 22 ETH, `isMintingRightLocked(636)` and `(640)` true,
      `tokenIdToLockId` = the new lock IDs, `totalLockedFaceETH` +44 ETH; if a
      custody contract is used, its ETH balance and recorded face +44 ETH.
- [ ] `ownerOf(636)` / `ownerOf(640)` unchanged; if an ERC-6551 account holds
      the token, no ownership cycle and the account is the recorded payee.
- [ ] Save hashes, receipts, block, read time; update
      `44-ETH-TWO-LOCK-PLAN.md`, `GO-LIVE-REPORT.md` and the Position Desk.
- [ ] Do not count the 44 ETH as Aave collateral unless WETH is actually
      supplied and the read `aEthWETH.balanceOf` / `getUserAccountData`
      collateral is non-zero (today both are 0).

## 6. Owner approvals and decisions required

- [ ] Approve the arrangement: two independent locks, 22 ETH each on 636 and
      640; and whether the 22 ETH is a **recorded face** (value 0, no ETH moves)
      or is **transferred to a custody contract** (which one, and its address).
- [ ] Approve the contract path: resolve the verified vault (frozen tiers and
      the oracle deviation) or order a **new deployment**; if new, approve
      lifting `FROZEN_TOKEN_1/2` (636 and 640) in the revised prototype.
- [ ] Approve the expiry and purpose strings for each lock, and any seizure
      recipient if the fence is used.
- [ ] Approve the oracle writes the deviation check needs (owner-only on
      `EWBGorillaOracle`, same owner `0xc82A…`): `setManualFloor` within 5% of
      22 ETH at lock time (manual floor 4.29 ETH now, fresh for 7 days), and
      `executePool()` if the pending pool/TWAP is to be used (`ewbPool()` is 0
      now; `getTWAPFloorExternal()` reverts "Pool not set").
- [ ] If the clone path is approved: approve `unlockMintingRights(2)` on
      `0x7B9f…9A08` and setting tiers to value 2 for 636 and 640 before the
      two lock calls.
- [ ] Approve the signing package once every §4 item is delivered and matches.
- [ ] Review the §5 evidence before the project report records the locks as
      complete.

## 7. Evidence already in the repository

- `44-ETH-TWO-LOCK-PLAN.md` — prepared calldata and reads (blocks
  26666885–26666904).
- `48-ETH-LOCK-ASSESSMENT.md`, `GO-LIVE-REPORT.md`, `DEPLOYMENT-STATUS.md`.
- `AAVE-6551-PATH.md`, `ERC6551-RINGFENCE.md`, `AUDIT-6551.md`,
  `IMPACT-ASSESSMENT-MINTING-RIGHTS-VS-RINGFENCE.md`,
  `ECOSYSTEM-BYTECODE-AUDIT.md`.
