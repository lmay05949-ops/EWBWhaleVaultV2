# #761 / #871 EPIC tier audit — WhaleVault V2

Read-only audit at block **26,727,622** (Ethereum Mainnet, chain 1). Nothing
signed, sent or changed. Only the tier assignment is proposed; existing locks
and minting are untouched.

## Correct vault

| Read | WhaleVault V1 `0x7048…07529` | WhaleVault V2 `0x7B9f…9A08` |
| --- | --- | --- |
| Code size | 8,562 bytes | 9,217 bytes |
| `owner()` | `0xc82A…46cf` | `0xc82A…46cf` |
| `tiersLocked()` | **true** (frozen) | **false** (assignable) |
| `paused()` | — | false |
| `tokenTiers(761)` | `(0, false)` unassigned | `(3, true)` |
| `tokenTiers(871)` | `(0, false)` unassigned | `(3, true)` |
| `lockCount()` / `totalLockedFaceETH()` | 0 / 0 | 2 / 630 ETH |

V1 cannot take a new tier; **V2 `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08` is the
store**. Its `setTokenTiers` is present (selector `0x4cbc311e`) and owner-only:
`eth_call` from `0xc82A…46cf` at this block succeeds, from another address
reverts.

## Tier numbering on the deployed V2 (read from its own getters)

| Getter | Value |
| --- | --- |
| `TIER_EPIC_ID()` | **0** |
| `TIER_SUPER_RARE_ID()` | 1 |
| `TIER_RARE_ID()` | 2 |
| `TIER_STANDARD_ID()` | 3 |
| `TIER_FLOOR_EPIC()` | 315 |
| `TIER_FLOOR_SUPER_RARE()` | 22 |
| `TIER_FLOOR_RARE()` | 10 |
| `TIER_FLOOR_STANDARD()` | 1 |

The face reads confirm the numbering: `calculateFaceValue([1])` = 315 ETH
(token 1 is tier 0), `calculateFaceValue([636,640])` = 630 ETH (both tier 0),
and `calculateFaceValue([761,871])` = **2 ETH** today because both are tier 3
(STANDARD, 1 ETH each). The prototype source in this repository uses EPIC = 3;
the deployed V2 answers EPIC = 0, so **0 is the correct EPIC identifier here**,
not 3.

## Proposed change

`setTokenTiers([761,871],[0,0])` on V2 only. Pre-state: #761 and #871 are
unminted (`ownerOf` reverts «ERC721: owner query for nonexistent token»),
`isMintingRightLocked` false and `tokenIdToLockId` 0 for both. Both existing
locks (IDs 1 and 2, face 630 ETH, tokens [636,640], lock 2 active, lock 1
inactive/expired) are untouched; they contain neither 761 nor 871.

Unsigned transaction (re-read nonce and fees before signing):

```json
{
  "chainId": 1,
  "from": "0xc82A59594560A3010F336ebe2e9CC4794DCD46cf",
  "to": "0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08",
  "value": "0x0",
  "nonce": 710,
  "data": "0x4cbc311e000000000000000000000000000000000000000000000000000000000000004000000000000000000000000000000000000000000000000000000000000000a0000000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000000000000002f90000000000000000000000000000000000000000000000000000000000000367000000000000000000000000000000000000000000000000000000000000000200000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000",
  "gasLimitEstimate": 40328,
  "gasPriceRead": "402579638",
  "decoded": "setTokenTiers(uint256[] [761,871], uint8[] [0,0])"
}
```

Owner wallet at the snapshot: nonce 710, balance 30,863,818,908,279,144 wei,
enough for the gas. After the transaction reads back to verify:

- `tokenTiers(761)` = `(0, true)` and `tokenTiers(871)` = `(0, true)`
- `calculateFaceValue([761,871])` = 630 ETH (315 ETH + 315 ETH)
- `lockCount()` still 2, `totalLockedFaceETH()` still 630 ETH,
  `isMintingRightLocked(761/871)` still false, `tokenIdToLockId(761/871)` 0,
  `ownerOf(761)` / `ownerOf(871)` still revert (no mint)

Caveats: V2 `0x7B9f…9A08` has no verified source recorded in this repository;
all values above are direct reads from the deployed code. The owner must
re-read `tiersLocked()` and the nonce immediately before signing.
