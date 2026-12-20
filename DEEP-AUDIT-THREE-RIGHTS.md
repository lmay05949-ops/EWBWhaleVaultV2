# Deep audit — the three-right EWB lock (22 / 315 / 315 ETH)

Read-only, 2026-12-20. Reads are from Ethereum Mainnet at block `26672400`
unless a block is named; no wallet was connected and no transaction was signed or
sent. Unavailable reads are never treated as zero.

**Conclusion:** the agreed three-right design is coherent, but the currently
deployed contracts cannot complete the lock-before-mint flow as specified. The
blocking findings are F-1 (the collection has no vault enforcement), F-2 (the
verified vault cannot set tiers), and F-3 (the oracle floor/deviation arithmetic
cannot accommodate 22 and 315 ETH under the current no-TWAP 50 ETH cap). A fresh
vault deployment alone does not resolve F-1 or F-3.

## A. Live contract state (evidence)

| Contract | Read | Value at block 26672400 |
| --- | --- | --- |
| Collection `0x0c06…e3A4` | `owner()` | `0xCbe253E5363C13bff96974BDA6fA0cc25D949696` |
| | `paused()` | `false` |
| | `isPoolSet()` | `true` |
| | `tokenPoolCount()` | `9,319` |
| | `totalSupply()` | `681` (681 + 9,319 = 10,000) |
| | `tokenPrice()` | `0.1 ETH` |
| | `whitelistTokensCount()` | `72` |
| | `whitelistSales()` / `defaultSales()` | `0` / `0` |
| | `ownerOf(636)` / `ownerOf(640)` | both `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| V1 vault `0x7048…07529` | `owner()` | `0xc82A…46cf` |
| | `lockCount()` | `0` |
| | `tiersLocked()` | **`true`** |
| | `totalLockedFaceETH()` | `0` |
| | `oracle()` | `0x5a82a37899219f58cBd21D7F1873554eb5A21bEe` |
| | `creditBridge()` / `deltaVault()` | both `0x6EF4276FC86d0Bf3DCC0321eeA18fbe6400e9D41` |
| Oracle `0x5a82…1bEe` | `owner()` | `0xc82A…46cf` |
| | `useManualFloor()` | `true` |
| | `manualFloorETH()` / `getFloorPriceETH()` | **4.29 ETH** / **4.29 ETH** |
| | `manualFloorSetAt()` / `manualFloorMaxAge()` | `1797585323` (2026-12-18 09:15:23 UTC) / `604800` (7 d); age 194,160 s = fresh |
| | `getETHUSDPrice()` | `1521.31320601` (18 decimals) |
| | `ewbPool()` | **zero**; `getTWAPFloorExternal()` reverts `Pool not set` |
| | `MAX_MANUAL_FLOOR_NO_TWAP()` | **50 ETH** |
| | `MANUAL_FLOOR_MAX_DEVIATION_BPS()` | `500` (±5%), not enforceable without a TWAP |
| | `chainlinkMaxAge()` | `3600` s |
| ERC-6551 registry `0x0000…5758` | code | 571 bytes |
| Recorded implementation `0xCe3f…f0FC` | code | **0 bytes — Not deployed** |
| WETH `0xC02a…6Cc2` | canonical address | 1 WETH = 1 ETH by `withdraw` |

## B. Findings

### F-1 — CRITICAL — the collection does not enforce the vault lock

The verified `ExposedWallsBanksy` source (Sourcify matchId 1922727, solc 0.8.4)
has no reference to `EWBWhaleVault`, a lock ID or `isMintingRightLocked`:

- `mint(bytes32[],uint256,uint256)` is **public payable**; it checks
  `onlyCompletedPool`, `!paused`, amount >0, `msg.value == tokenPrice * amount`
  and the whitelist branch only. It then picks random indices from the private
  `tokenPool`.
- `airdropList` and `airdropUser` are `onlyOwner` and also pick random indices;
  neither checks the vault.
- `_random(counter)` uses `block.difficulty` (0 post-Merge), `block.timestamp`,
  a counter and `msg.sender`; the minter can predict and re-roll the result by
  changing `_clientNumber`/iteration. `tokenPool` is private and not enumerable;
  there is no specific-token mint.

At block `26672400`, `paused` is false, `isPoolSet` is true and 9,319 tokens
remain. Any address can mint a token ID that has been locked in the vault, to
themselves, for 0.1 ETH. **Recording the three rights in the vault therefore
does not reserve those token IDs, and minting first cannot guarantee which three
IDs are produced.** The collection owner is `0xCbe253E5363C13bff96974BDA6fA0cc25D949696`,
not the 0xc82A admin, so `setPaused`/airdrop also need the collection owner's
signature.

### F-2 — HIGH — the verified V1 vault cannot accept tiers for fresh IDs

The verified source (`EWBWhaleVault`, Sourcify matchId 51382923, solc 0.8.19)
has `tiersLocked() == true` at `0x7048…`, with `lockCount() == 0`. Its
`setTokenTiers` requires `!tiersLocked`; every call for fresh IDs reverts
`TiersAlreadyLocked`. `lockTiers()` is irreversible and `setTokenTiers` cannot be
used afterwards. The `0x7B9f…9A08` clone has `tiersLocked() == false` but its
source is unverified, and its two locks already use 636 and 640.

### F-3 — HIGH — the oracle floor/deviation arithmetic conflicts with the three rights

The vault's `lockMintingRights` calculates face value from the immutable tier
floors (`EPIC 315 ETH`, `SUPER_RARE 22 ETH`, `RARE 10 ETH`, `STANDARD 1 ETH`)
and then requires the **batch average face** to be within ±5% of the oracle's
`getFloorPriceETH()`. The live oracle floor is **4.29 ETH** and
`getFloorPriceETH()` is fresh today. With that floor:

| Lock call | Batch average face | Deviation from 4.29 ETH | Result |
| --- | ---: | ---: | --- |
| `[r1]` (22 ETH) | 22 ETH | +412% | reverts `PriceDeviation` |
| `[r2]` (315 ETH) | 315 ETH | +7,241% | reverts `PriceDeviation` |
| `[r3]` (315 ETH) | 315 ETH | +7,241% | reverts `PriceDeviation` |
| `[r1,r2,r3]` (22+315+315) | 217.333 ETH | +4,966% | reverts `PriceDeviation` |

A single floor also cannot be within 5% of both 22 ETH and 315 ETH: the valid
floor ranges are 20.9–23.1 ETH for r1 and 299.25–330.75 ETH for r2/r3. They
overlap nowhere. To pass with one call `[r1,r2,r3]`, the batch average would
need a floor in 206.47–228.20 ETH — but the oracle's
`MAX_MANUAL_FLOOR_NO_TWAP` is **50 ETH** while `ewbPool()` is zero, so a
manual floor above 50 ETH (including 217 or 299.25–330.75) cannot be set until
the TWAP pool is set or the oracle is changed. Even 22.5 ETH (inside the 50 ETH
cap) works for r1 alone and fails r2/r3; 315-floor works for r2/r3 alone and
fails r1. This makes the stated "manual floor within 5% of 315 ETH
(299.25–330.75)" incompatible with including the 22 ETH right under one floor
and one batch.

### F-4 — HIGH — duplicate token IDs in one lock call double-count face

In the verified `lockMintingRights` source, the first loop checks
`tokenIdLocked[tokenIds[i]]` for all IDs **before any is set**, so `[x, x]` in
one call passes. The second loop sets the same mapping twice while `faceETH`
sums two floor values. One token ID can therefore be counted twice in
`totalLockedFaceETH` and in the lock's face. The three fresh IDs must be
distinct, and a corrected contract should reject duplicates; the deployed one
does not.

### F-5 — MEDIUM — tier IDs are unvalidated and disagree with the prototype

The verified vault uses `TIER_EPIC_ID = 0`, `TIER_SUPER_RARE_ID = 1`,
`TIER_RARE_ID = 2`, `TIER_STANDARD_ID = 3`. `setTokenTiers` performs no tier
range validation; `_getTierFloorWei` prices any value other than 0/1/2 as
**STANDARD (1 ETH)**. For the agreed rights the calls must be
`tokenIds = [r1,r2,r3]`, `tiers = [1,0,0]`; a prototype-numbered `[4,3,3]`
would silently book 1 ETH each. `lockTiers()` makes the error irreversible.
The `0x7048` vault also has no 636/640 exclusion and no existence/ownerOf check,
and it accepts unminted or third-party token IDs.

### F-6 — MEDIUM — no on-chain debt guard for unlock or revalue

The verified source also has R-1/R-2 from `EWB-Deployed-Vault-Source-Findings.md`:
`unlockMintingRights` consults no bridge debt and swallows the bridge callback in
`catch {}`; `revalueLock` can restate the face to 1 wei while credit stands.
`TOTAL_CREDIT_ETH` (6,391 ETH) is declared but not enforced in the verified
vault source; 652 ETH is below it arithmetically, not by a vault check.
Any new deployment copied from this source inherits those guards missing.

### F-7 — MEDIUM — the credit bridge pointers on the verified vault are miswired

`0x7048…` has `creditBridge()` and `deltaVault()` both pointing to
`0x6EF4276FC86d0Bf3DCC0321eeA18fbe6400e9D41`, not a verified bridge. The
verified `0x7B9f…` clone points `creditBridge()` to `0x4e66…` and `deltaVault()`
to `0x6EF4…`. Neither is the verified bridge `0xb414…BA57`. Since
`lockMintingRights` swallows `onLock` failures in `catch {}`, this pointer cannot
be relied on for credit; for the three-right lock it is not a lock blocker, but it
must not be reported as an active credit route.

### F-8 — MEDIUM — WETH backing accounts cannot exist yet

The recorded implementation `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC` has
**0 code bytes** at block `26672361`. No fresh ERC-6551 account can be created or
read, and no WETH balance on a predicted address can count as backing. The 22 /
315 / 315 WETH target is unverified today. A predicted address is not a deployed
account, and funding a predicted address before implementation deployment must not
be booked as backing.

### F-9 — INFORMATION — collection value and ownership reads

`totalSupply()` 681 and `tokenPoolCount()` 9,319 sum exactly to 10,000; the three
existing IDs 636 and 640 are minted and owned by `0xc82A…` (both excluded).
`whitelistTokensCount()` is 72, `whitelistSales()`/`defaultSales()` are 0. The
live `merkleRoot` is `0x6ac0886b4fde6c805064c866abbc48d190deb5e8b19103bfdc5f0fa14520bc87`.
Shareholder 1 has changed from the initial source value (`0x5db8…`) to
`0x9e9b668F1c56B8662d1933727D4D22606FBe5974`, so `updateShareholder1` has
been used; `withdraw()` pays the live shareholders 57/40/3 of whitelistSales and
82/15/3 of defaultSales, not the admin. These are collection facts, not vault
backing.

## C. What the three-right execution would have to be

No single sequence works with all existing contracts unless one of F-1 to F-3 is
changed or explicitly accepted by the owner. The possible routes are:

1. **Mint first, then lock the actual IDs**
   - Deploy the ERC-6551 implementation, create three accounts after minting, and
     fund 22 / 315 / 315 WETH; but during mint the collection must be paused by
     the collection owner or the public mint can still front-run the IDs.
   - Mint 3 tokens publicly for 0.3 ETH, read the actual token IDs from `Mint`
     logs, verify owners are `0xc82A…` and none is 636/640.
   - Set tiers `[1,0,0]` and lock the actual IDs in a fresh vault; set the
     oracle floor(s) to satisfy the ±5% batch rule.
2. **Fresh vault + fresh oracle/TWAP or changed oracle cap**
   - Required if lock-before-mint is mandatory; the current oracle's 50 ETH
     no-TWAP cap and 4.29 ETH floor cannot accommodate 22 or 315 faces.
   - The collection owner must pause the collection or a new minter must be
     deployed; the current collection has no specific-token or lock-aware mint.
3. **No route on the current verified `0x7048` vault without a fresh deployment**
   - `tiersLocked = true` prevents any fresh tier assignment.
   - Its `creditBridge` pointer is `0x6EF4…`, not verified `0xb414…`.

## D. Required decisions and checks before signing

- Choose: fresh verified vault deployment, or the unverified clone (labelled);
  no deployment is authorised here.
- Choose: who mints and how the collection's random token choice is handled;
  the collection owner's `setPaused`/airdrop cooperation is separate from the
  0xc82A admin wallet.
- Set the oracle floor(s) and verify the ±5% arithmetic for the chosen batch;
  current floor 4.29 ETH, no TWAP, 50 ETH no-TWAP cap.
- Confirm the three fresh actual token IDs after mint (not 636/640), then verify
  each ERC-6551 implementation/account code and WETH balance independently.
- Decide whether the missing debt guard (F-6) and fee/credit pointers (F-7) are
  in scope; do not describe them as ready credit.

Nothing was deployed, signed, or transferred. Every future transaction must be
reviewed on Etherscan against the exact function, arguments, value, target and
chain ID 1 before the owner signs it.
