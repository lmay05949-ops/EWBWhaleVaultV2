# V2 clone: live lock verification — 2026-12-23

Read-only check of the deployed V2 vault `0x7B9f…9A08` against Mainnet. Nothing
was signed, sent, transferred or approved. This records the **on-chain lock
record** the clone itself answers; it is not a verified source and it is not the
deed.

## 1. Which contract was read

| Item | Value |
| --- | --- |
| Target (`EWBWhaleVaultV2` clone) | `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08` |
| Verified source | **none**: unverified on Etherscan and Sourcify (404) |
| Verified `EWBWhaleVault` (read for comparison) | `0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529`, Sourcify matchId 51382923 |
| Collection | `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4` |
| Owner of the clone and of the verified vault | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| Block of the reads | `26,693,535` (2026-12-23 13:58:23 UTC) |

The clone has no published source, so its function and event names below are
matched by selector against the verified vault's ABI; the direct storage reads
(`isMintingRightLocked`, `tokenIdToLockId`, `getLock`) are the proof.

## 2. The locks the clone records

`lockCount()` = **2**, `totalLockedFaceETH()` = **630 ETH**,
`tiersLocked()` = **false**.

| Lock | Token IDs | Face | `lockedAt` | `expiresAt` | Active | Purpose |
| --- | --- | --- | --- | --- | --- | --- |
| **2** | 636, 640 | 630 ETH | 1792496915 (2026-10-20 11:48:35 UTC) | **0** | **true** | `EWB-V2-Epic-Collateral` |
| 1 | 636, 640 | 630 ETH | 1792165955 | 1823701916 (365-day term) | false | `WhaleVault Protocol Collateral Lock` |

- Lock **2** is the live lock. `expiresAt = 0` is recorded as no expiry; the
  verified vault source accepts `expiresAt == 0` as no expiry (finding A-10, see
  `Simply Vault Two/index.html`). The clone's own code is unverified, so this is
  read from its `getLock(2)` record, not from a source line.
- Lock **1** was unlocked: `unlockMintingRights(1)` succeeded at block
  `26233580`, emitting `MintingRightsUnlocked(1, 1792496687)`. Lock 2 was
  created 228 seconds later.
- Lock 2 is 630 ETH, not 652 ETH, and names **636 and 640**, not 9332, 9246 and
  8949.

## 3. Per-token reads

| Token ID | `isMintingRightLocked` (clone) | `tokenIdToLockId` (clone) | `tokenTiers` (clone) | `ownerOf` on the collection | Verified vault |
| --- | --- | --- | --- | --- | --- |
| 636 | **true** | **2** | tier 0, assigned true | `0xc82A…46cf` | not locked |
| 640 | **true** | **2** | tier 0, assigned true | `0xc82A…46cf` | not locked |
| 9332 | false | 0 | tier 0, assigned false | `0xc82A…46cf` | not locked |
| 9246 | false | 0 | tier 0, assigned false | `0xc82A…46cf` | not locked |
| 8949 | false | 0 | tier 0, assigned false | `0xc82A…46cf` | not locked |

The verified vault reads `lockCount()` **0**, `totalLockedFaceETH()` **0**, and
`tiersLocked()` **true** at the same block.

## 4. Transaction receipts

- **Lock 2:** transaction
  `0x32d37dda6e00b080c59589630fa6a390b7e3ceb4c5b01d4f7a0aee63ab652c0a`,
  block `26233598` (2026-10-20 11:48:35 UTC), status **Success**, to
  `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08`. Its receipt logs emit
  `MintingRightsLocked(lockId=2, tokenIds=[636,640], faceValueETH=630 ETH,
  faceValueUSD=1502552.835 USD, purpose="EWB-V2-Epic-Collateral", expiresAt=0)`
  (topic `0x279892901b6dbd8c7626a8b488ab9b1a67654c3f9a36d4ad4238203fa352bfbe`).
- **Unlock 1:** transaction
  `0x54fb96abda36943eb606c15fbdcb2e3a321a0c6c8dc6c5f6c2b7c65b25dcce58`,
  block `26233580`, status **Success**, emitting
  `MintingRightsUnlocked(lockId=1, timestamp=1792496687)` (topic
  `0x3d202d1311fb877b0e9e0c61c82860337c5a2078ec8eab96b51a080912bb9bfb`).
- The clone has 18 transactions in total, all sent by the owner wallet
  `0xc82A…46cf`; the latest, at block `26248762`, is a failed
  `Lock Minting Rights` call (out of gas, token `3153`).

## 5. Selectors used

Verified against the clone's own transactions:

| Function | Selector |
| --- | --- |
| `setTokenTiers(uint256[],uint8[])` | `0x4cbc311e` |
| `lockMintingRights(uint256[],string,uint256)` | `0xe87d55fa` |
| `unlockMintingRights(uint256)` | `0xd56d0faa` |
| `lockTiers()` | `0x9828e118` |
| `lockCount()` | `0x9b10b6f5` |
| `totalLockedFaceETH()` | `0xb1ee925d` |
| `getLock(uint256)` | `0xd68f4dd1` |
| `isMintingRightLocked(uint256)` | `0xa6cd5f88` |
| `tokenIdToLockId(uint256)` | `0x63ee75fd` |
| `tokenTiers(uint256)` | `0x818f2e42` |

## 6. How to re-check, and what it does not prove

Read-only, at one block:

1. On the clone call `isMintingRightLocked(636)`, `isMintingRightLocked(640)`,
   `tokenIdToLockId(636)`, `tokenIdToLockId(640)` — expect `true` and `2`.
2. Call `getLock(2)` — expect token IDs `[636,640]`, 630 ETH, active `true`,
   `expiresAt` `0`, purpose `EWB-V2-Epic-Collateral`.
3. On the verified vault call `lockCount()` — expect `0`.
4. Read the lock transaction's receipt — expect status Success and the
   `MintingRightsLocked` log above.

**Proves:** the clone's own record locks tokens 636 and 640 under lock 2, and the
two mappings agree with that lock.

**Does not prove:** that the clone's source is verified (it is not), that the
collection enforces the vault lock on transfer (it does not), that any deed or IP
is assigned to a lender, or that the 652 ETH lock over 9332, 9246 and 8949 exists
(9332, 9246 and 8949 read unlocked on both vaults). No 730-day term is recorded
on the clone; lock 2 has no expiry.

Links:

- Clone: https://etherscan.io/address/0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08
- Verified vault: https://etherscan.io/address/0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529
- Lock 2 transaction: https://etherscan.io/tx/0x32d37dda6e00b080c59589630fa6a390b7e3ceb4c5b01d4f7a0aee63ab652c0a
- Unlock 1 transaction: https://etherscan.io/tx/0x54fb96abda36943eb606c15fbdcb2e3a321a0c6c8dc6c5f6c2b7c65b25dcce58
