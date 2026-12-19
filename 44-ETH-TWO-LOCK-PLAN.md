# Two 22 ETH locks (44 ETH): prepared transactions and reads (read-only)

2026-12-19. Prepared for the owner's signature. Nothing is sent, signed,
approved or moved. Reads are from `https://ethereum-rpc.publicnode.com` at blocks
`26666885`–`26666904`; no wallet was connected and no gas was estimated (the
estimate would revert today — see §4).

## 0. Summary

- Proposed: two separate locks of **22 ETH each**, one against token ID **636**
  and one against token ID **640** (44 ETH total).
- The contract does not take the amount. `lockMintingRights(uint256[] tokenIds,
  string purpose, uint256 expiresAt)` records a face that is the **sum of the
  tokens' tier floors**; a tier is assigned with `setTokenTiers`, and on the
  verified vault `tiersLocked()` is **true — the tiers are frozen,
  irreversibly**.
- **At this block both locks revert**, and the value is 0 (a lock records state
  and moves no ETH):
  - on the verified `EWBWhaleVault` `0x7048…7529`: `TierNotAssigned(636)` /
    `TierNotAssigned(640)` — both tokens hold tier 0 (unassigned), tiers are
    frozen;
  - on the unverified `EWBWhaleVaultV2` clone `0x7B9f…9A08`:
    `TokenIdAlreadyLocked(636)` / `TokenIdAlreadyLocked(640)` — the clone's lock
    2 already names both tokens;
  - even a token that has a tier (token 1, tier 8) reverts on the oracle check:
    `"MEV: price deviation >5%"` (block 26666900).

## 1. Addresses and terms, as read

| Read (block 26666885–26666891) | `EWBWhaleVault` `0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529` (verified, Sourcify 51382923) | `EWBWhaleVaultV2` `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08` (unverified source) |
| --- | --- | --- |
| `owner()` | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` | `0xc82A…46cf` |
| `paused()` | false | false |
| `lockCount()` | **0** | **2** |
| `totalLockedFaceETH()` | 0 | 630 ETH |
| `getVaultStats()` | 0, 0, 0 | 2, 630 ETH, 971,987.25 USD |
| `tiersLocked()` | **true (frozen)** | false |
| `tokenTiers(636)` / `(640)` | **0 / 0** | **0 / 0** |
| `tokenIdLocked(636)` / `(640)` | false / false | **true / true** |
| `calculateFaceValue([636])` | reverts `TierNotAssigned(636)` | 315 ETH (USD 485,993.625…) |
| `calculateFaceValue([640])` | reverts `TierNotAssigned(640)` | 315 ETH (USD 485,993.625…) |
| `calculateFaceValue([1])` | 1 ETH (tier 8) | — |
| Lock records (`getLock`) | none | 1: ids [636, 640], 630 ETH face, active false, expiresAt `1823701916`, "WhaleVault Protocol Collateral Lock"; 2: ids [636, 640], 630 ETH face, active true, no expiry, "EWB-V2-Epic-Collateral" |
| `TIER_FLOOR_*()` | STANDARD 1, RARE 10, EPIC 315, SUPER_RARE 22 (whole ETH; face in wei) | the same |
| `LTV_*()` (bps) | 800 / 1,500 / 3,000 / 2,500 | the same |
| `PRECISION()` | 10,000 | 10,000 |

Other fixed addresses: EWB NFT `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4`
(`ownerOf(636)` = `ownerOf(640)` = `0xc82A…46cf`, block 26666748); EWBGorillaOracle
`0x5A82A37899219f58cBd21D7F1873554eb5A21bEe` (`getFloorPriceETH()` 4.29 ETH,
`getETHUSDPrice()` 1,542.83690567 USD, block 26666885); the verified
`EWBCreditBridge` `0xb414…BA57` is **not** the vault's `creditBridge()` — that
read is `0x6EF4…9D41` (no verified source), and the bridge's immutable
`whaleVault` is `0x2E4C…2738D`, so a lock on either vault reaches no bridge.

## 2. The two prepared transactions (unsigned, value 0)

Chain 1; `from` `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` (nonce **685**,
read at block 26666904; 0.000193 ETH, 1.324975 USDC, 0 WETH); `value` **0**;
called function `lockMintingRights(uint256[],string,uint256)`, selector
`0xe87d55fa`, returns `uint256 lockId`. Expiry is the owner's choice; the hex
below uses `expiresAt` **1829249255** (2027-12-19 20:47:35 UTC) and purpose
strings "EWB 22 ETH lock - token 636" / "…640" — both placeholders to agree
before signing (0 is accepted as no expiry per R-4).

Rejected today at the verified vault `0x7048…7529`:

    tx 636: to 0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529  value 0
    0xe87d55fa000000000000000000000000000000000000000000000000000000000000006000000000000000000000000000000000000000000000000000000000000000a0000000000000000000000000000000000000000000000000000000006d0820e70000000000000000000000000000000000000000000000000000000000000001000000000000000000000000000000000000000000000000000000000000027c000000000000000000000000000000000000000000000000000000000000001b45574220323220455448206c6f636b202d20746f6b656e203633360000000000

    tx 640: to 0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529  value 0
    0xe87d55fa0000000000000000000000000000000000000000000000000000000000000060000000000000000000000000000000000000000000000000000000000000a0000000000000000000000000000000000000000000000000000000006d0820e700000000000000000000000000000000000000000000000000000000000000010000000000000000000000000000000000000000000000000000000000000280000000000000000000000000000000000000000000000000000000000000001b45574220323220455448206c6f636b202d20746f6b656e203634300000000000

If the owner chooses the unverified clone `0x7B9f…9A08` instead, the same
calldata is sent to that address; it reverts `TokenIdAlreadyLocked` for both.

## 3. What each call returns today (eth_call, from the owner, read-only)

| Call (block 26666900) | Result |
| --- | --- |
| `0x7048…` `lockMintingRights([636], …, expiry)` | reverts `TierNotAssigned(636)` (`0x7acb76dc…027c`) |
| `0x7048…` `lockMintingRights([640], …, expiry)` | reverts `TierNotAssigned(640)` (`0x7acb76dc…0280`) |
| `0x7048…` `lockMintingRights([1], …, expiry)` | reverts `"MEV: price deviation >5%"` (the oracle check) |
| `0x7B9f…` `lockMintingRights([636], …, expiry)` | reverts `TokenIdAlreadyLocked(636)` (`0xe8fc6b11…027c`) |
| `0x7B9f…` `lockMintingRights([640], …, expiry)` | reverts `TokenIdAlreadyLocked(640)` (`0xe8fc6b11…0280`) |

## 4. Amounts and face — resolved by reads (block 26666930–26666934)

The contract takes no amount. For a lock to record 22 ETH against one token,
that token's tier floor must be 22 ETH. `tokenTiers(tokenId)` returns
`(uint8 tier, bool assigned)`:

| Read | Verified `0x7048…` | Clone `0x7B9f…` |
| --- | --- | --- |
| `tokenTiers(636)` | tier 0, **assigned false** | tier 0, assigned true |
| `tokenTiers(640)` | tier 0, **assigned false** | tier 0, assigned true |
| `tokenTiers(1)` | tier 8, assigned true | tier 0, assigned true |
| `tiersLocked()` | **true (frozen)** | false |

The tier floor for a tier value (verified source's `_getTierFloorWei`, matched by
`calculateFaceValue` on the clone):

| Tier value | Verified `0x7048…` | Clone `0x7B9f…` |
| --- | --- | --- |
| 0 | 315 ETH (EPIC) | 315 ETH (EPIC) |
| 1 | **22 ETH (SUPER RARE)** | 10 ETH (RARE) |
| 2 | 10 ETH (RARE) | **22 ETH (SUPER RARE)** |
| 3 (or any other) | 1 ETH (STANDARD) | 1 ETH (STANDARD) |

- Verified vault: 636 and 640 are **unassigned** (assigned false) and
  `tiersLocked` is true — no tier can be assigned now; `calculateFaceValue` and
  `lockMintingRights` both revert `TierNotAssigned`. Its 22 ETH tier is value 1,
  which cannot be set on 636 or 640.
- Clone: both tokens are tier 0 (assigned) → `calculateFaceValue` reads 315 ETH
  each (the recorded 630 ETH pair). Its 22 ETH tier is value 2; `tiersLocked` is
  false, so tiers can still be set there — but both tokens are `tokenIdLocked`
  on lock 2, so a fresh lock reverts `TokenIdAlreadyLocked` until lock 2 is
  unlocked.
- The `"MEV: price deviation >5%"` revert: the vault checks the batch's average
  floor against the oracle floor within `SNAPSHOT_MAX_DEV_BPS` (500, ±5%).
  Token 1's floor is 1 ETH (tier 8 → the "other" branch) against an oracle
  floor of **4.29 ETH** — 76.7% > 5% → revert. A batch averaging 22 ETH would
  need the oracle floor within 5% of 22 ETH (`setManualFloor`, owner-only;
  oracle owner `0xc82A…`), or it reverts the same way.
- Oracle at block 26666930: useManualFloor true; manualFloorETH 4.29 ETH;
  manualFloorSetAt 1797585323 (age 1.49 days < max age 7 days);
  MANUAL_FLOOR_MAX_DEVIATION_BPS 500; chainlinkMaxAge 3600; ETH/USD feed
  `0x5f4ec3df9cbd43714fe2740f5e3616155c5b8419` answers 1,542.83690567 USD,
  updated 1797710699 (2,916 s before the block timestamp — fresh against
  3,600 s); `ewbPool()` **0** → `getTWAPFloorExternal()` reverts "Pool not set";
  `pendingPool` `0x86cafd03d427681ce9b6854392bdb13d7290897f` queued at
  1796644355, timelock 172,800 s already elapsed (1,069,260 s), so
  `executePool()` is the owner's to call.

No 22 ETH figure is recorded on either contract today; a lock records the tier
floor, not an amount.

## 5. Withdrawal controls (the terms the owner is agreeing to)

- `lockMintingRights`, `unlockMintingRights(lockId)` and
  `revalueLock(lockId, newFaceETH, newFaceUSD)` are `onlyOwner` — owner
  `0xc82A…46cf`; the lock moves no NFT and holds no ETH (both vaults' ETH
  balance is 0), and the NFT stays at `0xc82A…46cf`.
- Unlock checks only that the lock is active: no debt check, no return of WETH
  (findings R-1, S-9); revalue can restate the face with no check against
  deployed credit (R-2); tiers are irreversible on the verified vault.
- The lock's `expiresAt` may be 0 (no expiry) on the deployed vault (R-4); an
  expiry in the past reverts `ExpiryInPast`.
- `paused()` false on both; `pause()/unpause()` are the owner's.
- The 0.03 ETH in the V2 credit bridge `0x4e66…4d58` (owner `0xc82A…46cf`) is
  the only ETH in the system and is separate from either lock; the owner can
  call its `emergencyWithdraw()` (docs; not simulated here).

## 6. What blocks execution, and what the owner decides

1. **Verified vault `0x7048…`**: tiers frozen with 636 and 640 untiered →
   `TierNotAssigned`; even tiered token 1 fails on `"MEV: price deviation
   >5%"` from the oracle. A lock there needs the owner to deal with the oracle
   deviation first, and then the tier problem (frozen).
2. **Clone `0x7B9f…`**: unlock lock 2 first (owner-only), then set tiers to
   the 22 ETH tier (the clone's tier index for 22 ETH is not verified — its
   source is unverified and only tier 0 → 315 ETH was read), then two
   `lockMintingRights` calls; the clone's lock terms (face 630 ETH, two locks
   on the same tokens) are its own record, not the verified vault's.
3. **Bridge**: whichever vault locks, the callback `creditBridge()` is
   `0x6EF4…9D41` (no verified source), the verified bridge `0xb414…BA57` has
   0 ETH and points at `0x2E4C…2738D` — so a lock credits no bridge, no USDC
   and no Aave account.
4. **Order for signing**: the owner's wallet estimates gas on signing; do not
   sign the prepared calldata as it stands, because it reverts at block
   26666904.

Read-only: no transaction has been sent; no wallet has been connected.
