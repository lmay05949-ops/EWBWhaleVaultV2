# Go-live answers — the adviser's two questions

Status: **HOLD**. A written answer only: nothing is deployed, signed, minted,
transferred or approved by this document. Every figure below is taken from the
existing project records named beside it; no new chain read was made for this
file.

## 1. "Send the existing escrow contract address first"

**No escrow contract is deployed, so there is no escrow address to send.**

| Candidate | Address | Deployed? | Verified source? | Record |
| --- | --- | --- | --- | --- |
| `ThreeRightSharedEscrow.sol` (one `RightEscrow` per right, 315×3 = 945 ETH stated face) | — | **No** — source model only | No | `EWB-Lock-Adapter/docs/EWB-Three-Liquidation-Rights-Shared-Escrow-Test-Plan.md` §13: "No deployment and no transaction: the contract is a model; it reads no deployed escrow." |
| `EWBWhaleVault` (minting-rights vault that locks and unlocks rights per token ID) | `0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529` | **Yes**, Ethereum Mainnet | **Yes**, Sourcify matchId `51382923`, solc 0.8.19 | `EWBWhaleVaultV2/README.md` §1; `THREE-RIGHT-ERC6551-CHECKLIST.md` |
| `EWBWhaleVaultV2` clone | `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08` | Yes | **No** (unverified) | `README.md` §1; `THREE-RIGHT-ERC6551-CHECKLIST.md` |

The deployed verified vault `0x7048…07529` is the only live contract that locks
minting rights. Read at block `26672361` (`THREE-RIGHT-ERC6551-CHECKLIST.md`):

- `owner()` = `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` (the agreed
  administrator), `oracle()` = `0x5a82a37899219f58cBd21D7F1873554eb5A21bEe`,
  `lockCount()` = 0, `totalLockedFaceETH()` = 0, `tiersLocked()` = **true**,
  `creditBridge()` and `deltaVault()` = `0x6EF4276FC86d0Bf3DCC0321eeA18fbe6400e9D41`
  (not a verified bridge).
- It locks and unlocks per token ID under the owner, rejects a duplicate lock
  (`TokenIdAlreadyLocked`), and exposes `getLock`, `lockCount`,
  `totalLockedFaceETH`, `tokenTiers`, `tokenIdLocked`, `tokenIdToLockId`,
  `isMintingRightLocked`.

Against the go-live list, `0x7048…07529` meets only part of it:

| Requirement | `0x7048…07529` | Evidence |
| --- | --- | --- |
| Lock/unlock under the administrator | Yes | owner `0xc82A…`, owner-only calls |
| Identify each right separately | Yes, by token ID | `getLock`, `tokenIdToLockId` |
| Prevent duplicate locks | Yes | `TokenIdAlreadyLocked` |
| Unauthorised unlock blocked | Yes | owner-only unlock |
| Hold or verify each right's own WETH backing | **No** — it records face only; no WETH, no ERC-6551 | verified source; `DEEP-AUDIT-THREE-RIGHTS.md` F-8 |
| Record the collection and actual token ID | Token ID only; no collection or ERC-6551 account check | F-5 |
| Credit bridge callbacks | **No** — `onLock` failure swallowed | F-6 |
| Expose owner / lock status / records | Yes | verified ABI |
| Fresh tiers for the three fresh IDs | **No** — `tiersLocked()` is true; `setTokenTiers` reverts `TiersAlreadyLocked` | F-2 |

The unverified clone `0x7B9f…9A08` has `tiersLocked()` false but its two
existing locks are on **636 and 640** (the excluded IDs), its source is
unverified, and its `creditBridge()` is `0x4e66…`, `deltaVault()` is `0x6EF4…`.

**The fresh contract built for the three rights** is
`EWBWhaleVaultV2/contracts/EWBWhaleVaultFresh.sol` (with
`EWBFloorOracleFresh.sol` and `EWBBackingVerifier.sol`). It is source and
tests only — **not deployed**; 102 of 102 Forge tests passed on `32b0fb6`
(job `156279800775`, Mainnet fork block 26672620). It covers the list:

- lock/unlock under the fixed administrator `0xc82A…`, per-right records,
  duplicate rejection in one call and across calls, 636/640 refused on-chain;
- each right's actual minted token ID read with `ownerOf` (must be the
  administrator) and bound to exactly one reserved right;
- each right's ERC-6551 account created through the canonical registry
  `0x000000006551c19487814612e58FE06813775758` and required to have code and
  a matching `token()` binding;
- WETH backing read per account by `EWBBackingVerifier` (22 / 315 / 315, never
  pooled; empty code prints `Not deployed`);
- credit-bridge back-pointer check and surfaced callbacks; unlock refused while
  debt stands;
- views for owner, lock status, balances, accounts and lock records.

**Answer to send:** there is no deployed escrow; the live verified locking
contract is `0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529` (Sourcify matchId
51382923) and it cannot take new tiers or hold WETH; the intended contract for
the three fresh rights is the fresh vault above, to be deployed once (not a
duplicate escrow). Choosing between reusing `0x7048…` (limited) and deploying
the fresh vault is the open decision.

## 2. "Do you want to change the three rights into NFTs, or keep them tokenless?"

**The three rights are NFTs; ERC-6551 applies to them.** They are freshly
minted tokens of the existing collection
`0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4`; the actual token IDs are read
from the collection's `Mint` events after minting, and one ERC-6551 account is
created for each actual token ID through the canonical registry. Nothing is
locked before minting: `reserveRight` records a right with no token ID and
`bindRight` names the actual minted ID afterwards. "Tokenless" only described
the phase before minting, when no token ID exists yet.

Fixed terms: right 1 = 22 ETH face / 22 WETH backing; right 2 = 315 ETH /
315 WETH; right 3 = 315 ETH / 315 WETH; total 652 ETH / 652 WETH; 636 and 640
excluded; backing separate per right; WETH is 1:1 ETH by `withdraw`, not USDC.

## 3. What does not exist yet

- No escrow or fresh vault deployment address.
- The recorded ERC-6551 implementation `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC`
  had 0 code bytes at block `26672361`; an implementation must be deployed and
  verified before any account exists.
- No three fresh token IDs, no three account addresses, no WETH backing, no
  transaction hashes. Nothing has been signed, minted, locked or sent.
