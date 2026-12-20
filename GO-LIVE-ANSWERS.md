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

## 3. The four requested Mainnet addresses

Asked for on Mainnet: fresh EWB Whale Vault, EWB Credit Bridge, ERC-6551 account
implementation, Fresh Floor Oracle. **All four are Not deployed** — they exist as
reviewed source and passing tests in this repository only (105/105 Forge tests
on commit `7358c5b`, job `156290551720`, Mainnet fork block 26672777). No
deployment address or Etherscan link exists for any of them.

| Requested contract | Mainnet address | Status |
| --- | --- | --- |
| Fresh EWB Whale Vault (`contracts/EWBWhaleVaultFresh.sol`) | — | **Not deployed** |
| EWB Credit Bridge (the corrected bridge with `whaleVault()`, `deployedForLock()`, `ltvBps()`, callbacks; `contracts/EWBCreditBridge.sol`) | — | **Not deployed** |
| ERC-6551 account implementation (`contracts/EWBTokenBoundAccount.sol`) | — | **Not deployed** (the recorded predicted `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC` had 0 code bytes at block 26672361) |
| Fresh Floor Oracle (`contracts/EWBFloorOracleFresh.sol`) | — | **Not deployed** |

Existing verified Mainnet contracts, for context only — **not** the four above:

- EWBWhaleVault (verified, Sourcify matchId 51382923): `0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529` — `tiersLocked()` is true, no WETH custody, no ERC-6551 binding, `creditBridge()` points at unverified `0x6EF4…9D41`; it cannot take the three fresh tiers.
- EWB Credit Bridge (verified, Sourcify 51561995): `0xb4145e014A8338531f136FE73ECFed0dd452BA57` — its immutable `whaleVault()` is `0x2E4C…2738D`, not the whale vault, and it holds 0 ETH; not the bridge for this flow.
- Live Floor Oracle: `0x5a82a37899219f58cBd21D7F1873554eb5A21bEe` (single manual floor, no TWAP pool).
- Collection: `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4`; ERC-6551 registry: `0x000000006551c19487814612e58FE06813775758`; WETH: `0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2`; USDC: `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48`.

Read-only preflight: `scripts/go-live-preflight.sh` and
`.github/workflows/go-live-preflight.yml` read, at one pinned Mainnet block,
the fixed contracts, the collection, the oracle, the existing route and — once
supplied as `GO_LIVE_VAULT_ADDRESS` / `GO_LIVE_BRIDGE_ADDRESS` /
`GO_LIVE_FUNDING_ADDRESS` repository variables or workflow inputs — the fresh
vault's owner, oracle, `tiersLocked`, limits and `creditBridge`, the bridge's
`whaleVault()` back-pointer, oracle, USDC, funding address, LTV, per-lock cap
and term, and the funding address's USDC balance and allowance. Missing code
prints `NOT DEPLOYED`; a failed read prints `Unavailable`, never zero. It
sends no transaction and needs no wallet or key.

## 4. What does not exist yet

- No escrow or fresh vault deployment address.
- The recorded ERC-6551 implementation `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC`
  had 0 code bytes at block `26672361`; an implementation must be deployed and
  verified before any account exists.
- No three fresh token IDs, no three account addresses, no WETH backing, no
  transaction hashes. Nothing has been signed, minted, locked or sent.

## 5. Read-only preflight result (Mainnet)

Run by `.github/workflows/go-live-preflight.yml` on commit `43b21be`, job
`156300713769`: **0 failures**. Read-only at one pinned Mainnet block; no
wallet, no key, no transaction.

- Block **26672930**, timestamp **1797785855**, chain id 1.
- Fixed contracts have code: registry `0x0000…5758` (571 bytes), collection
  `0x0c06…e3A4` (12,260 bytes), WETH `0xC02a…6Cc2` (3,124 bytes), USDC
  `0xA0b8…eB48` (2,186 bytes), live oracle `0x5a82…1bEe` (6,404 bytes).
  `USDC.decimals()` = 6; `WETH.symbol()` = "WETH".
- Collection: `owner()` `0xCbe253E5363C13bff96974BDA6fA0cc25D949696`,
  `paused()` false, `totalSupply()` 681, `tokenPoolCount()` 9,319.
- Live oracle `0x5a82…1bEe` (not the fresh oracle): `getETHUSDPrice()`
  1537.51807505 (18 dec), `getFloorPriceETH()` / `manualFloorETH()` 4.29 ETH,
  `manualFloorSetAt()` 1797585323 (age 200,532 s, fresh against
  `manualFloorMaxAge()` 604,800), `chainlinkMaxAge()` 3600, `owner()`
  `0xc82A…46cf`. `getTierFloorETH(0..3)` and `maxManualFloorNoTwap()` read
  `Unavailable` on the live oracle (it has no per-tier floor getters).
- Existing verified route (context only): `0x7048…7529` `owner()`
  `0xc82A…46cf`, `tiersLocked()` true, `lockCount()` 0, `creditBridge()`
  `0x6EF4276FC86d0Bf3DCC0321eeA18fbe6400e9D41`; `0xb414…BA57`
  `whaleVault()` `0x2E4C26B33Ae96823e1c37cDbCB28dF0169A2738D`.
- Fresh EWB Whale Vault: **NOT DEPLOYED** (no address supplied).
- Corrected EWB Credit Bridge: **NOT DEPLOYED** (no address supplied).
- Borrower `0xc82A…46cf`: USDC balance 1,324,975 base units (1.324975 USDC);
  ETH balance 0.000193226908279146 ETH.
- Not checkable yet (contracts not deployed): fresh vault `owner`/`oracle`/
  `tiersLocked`/limits/`creditBridge`, bridge `whaleVault()` back-pointer,
  bridge oracle/USDC/funding address/LTV/per-lock cap/term, funding address
  USDC balance and allowance. The script prints these as `NOT DEPLOYED` /
  `Unavailable` until `GO_LIVE_VAULT_ADDRESS` and `GO_LIVE_BRIDGE_ADDRESS`
  (and optionally `GO_LIVE_FUNDING_ADDRESS`) are supplied.

## 6. "Debt tokens" — the distinction

**By "debt tokens" we mean (a): the on-chain USDC debt/loan records the credit
bridge creates. We do not mean a new ERC-20 debt token. The bridge mints none.**

- **What `EWBCreditBridge.finance(lockId, borrower, principalUsdc)` creates**
  (`contracts/EWBCreditBridge.sol`): an on-chain `Loan` record — `loanId`,
  `lockId`, `borrower`, `principalUsdc`, `outstandingUsdc`, `repaidUsdc`,
  `recoveredUsdc`, `writtenOffUsdc`, `faceValueETH`, `faceValueUSD`,
  `fundedAt`, `dueAt`, `closed`, `defaulted` — readable through
  `loanSummary(loanId)` and `loanTerms(loanId)`. The same call transfers USDC
  from the configured `fundingAddress` to the borrower
  (`USDC.transferFrom(fundingAddress, borrower, principalUsdc)`), so the
  funding address must hold the USDC and have approved the bridge first. No
  ERC-20 is minted by the bridge. `repay`/`repayFor`, `markDefault`,
  `writeOff` and the `beforeUnlock`/`beforeWithdraw` guards update or read
  that record.
- **What it does not do:** it creates no ERC-20 debt token, it does not touch
  Aave, and it does not treat the 315/22 ETH face as redeemable ETH or as a
  Circle guarantee. Locking in the vault (`lockMintingRights`) moves no WETH
  and creates no USDC or debt records; finance is a separate later transaction
  per lock, only when the bridge is deployed, wired (`whaleVault()` points at
  the vault) and the funding address is funded.
- **The only ERC-20 debt token in the project is Aave's, not ours.** Aave's
  USDC variable debt token is the external contract
  `0x72E95b8931767C79bA4EeE721354d6E99a61D004` (confirmed as
  `variableDebtTokenAddress` in `AAVE-6551-PATH.md`, `FIX-6551.md`,
  `deploy-payload.json`). It exists only if borrowing happens on Aave through
  the separate delegatee path (`EWBDrawdownDelegatee.sol`, which calls Aave's
  `Pool.borrow(USDC, amount, 2, 0, onBehalfOf)` after the ERC-6551 account
  gives `approveDelegation` on that debt token). That path is not the credit
  bridge and is not part of the three-lock-then-finance sequence.

**Agreed transaction order, nothing signed yet:**

1. The agreed allocation uses three **existing** tokens already held by the
   administrator wallet in the collection `0x0c06…e3A4` — 4283 (tier 1, 22 ETH
   / 22 WETH), 5919 and 6037 (tier 0, 315 ETH / 315 WETH each), 6234 spare
   (verified at block 26673284, preflight job `156324420200`). No mint step is
   needed. The controlling route is reserve-first (`DEV-PIN.md`):
   `reserveRight` separately in the collection `0x0c06…e3A4`; actual token IDs
   are 4283, 5919 and 6037 (never guessed; 636 and 640 excluded); if fresh
   tokens are ever chosen instead, capture their IDs from the `Mint` events.
2. Open each token's ERC-6551 account through the canonical registry and fund
   each account with its own WETH (22 / 315 / 315). The fresh vault requires
   the account to exist, be bound, and hold its own WETH **before** it accepts
   the right (`BackingShort` otherwise).
3. Assign tiers `[1,0,0]` (22 / 315 / 315 ETH).
4. Call `lockMintingRights` once per NFT (three calls, one token each), so each
   right has its own lock ID; confirm the three events and total face 652 ETH.
5. Only then, if the credit facility is deployed, wired and funded, call
   `finance(lockId, borrower, principalUsdc)` per approved loan — a separate
   transaction that creates the on-chain USDC loan record and moves USDC.
   No ERC-20 debt token is minted.
