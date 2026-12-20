# Remediation specification — three-right EWB lock

Tied to audit commit `e2c4754` (deep audit in `DEEP-AUDIT-THREE-RIGHTS.md`).
Status: **HOLD**. This is a specification for review only; it authorises no
deployment, signing, minting, approval or transfer.

## 0. Fixed scope

- One collection: `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4`.
- Three fresh rights: **22 ETH**, **315 ETH**, **315 ETH**; total **652 ETH**.
- Each right has its own ERC-6551 account and its own verified WETH backing
  (22 / 315 / 315 WETH); balances are never pooled or counted twice.
- Administrator/emergency controller: `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`.
- Existing token IDs **636 and 640** are excluded from the three fresh rights.
- The agreed face values are not to be reduced to make a validation pass; the
  deviation rule is not to be weakened or bypassed.

## R1 — Oracle and pricing validation

The current oracle at `0x5a82a37899219f58cBd21D7F1873554eb5A21bEe`, read at
block `26672400`, has manual floor **4.29 ETH**, `manualFloorSetAt` 1797585323
(fresh), `manualFloorMaxAge` 604800, `ewbPool()` zero, `MAX_MANUAL_FLOOR_NO_TWAP()`
**50 ETH**, and `MAX_MANUAL_FLOOR_DEVIATION_BPS()` 500.

Because the vault's `SNAPSHOT_MAX_DEV_BPS` compares the batch **average** face
against the single floor, neither a 22 ETH right nor a 315 ETH right passes at
4.29 ETH, and no floor above 50 ETH can be set while `ewbPool()` is zero.
Requirement:

1. Establish a pricing source that evaluates each right's face against its own
   valid tier floor without weakening the ±5% deviation check. A single 4.29 ETH
   floor is valid only if the price basis is proven to be 4.29 ETH for the batch;
   it is not valid for 22 or 315 ETH.
2. If the single-floor batch model is retained, the batch average must be covered:
   `[22,315,315]` averages 217.333 ETH, so the floor must be 206.47–228.20 ETH
   and the oracle must permit that floor (the current no-TWAP cap is 50 ETH).
   Alternatively, lock each tier against a separately verified floor: 20.9–23.1 ETH
   for right 1 and 299.25–330.75 ETH for rights 2 and 3; a single floor cannot
   satisfy both ranges.
3. A missing, stale or zero floor must revert/print `Unavailable`, never be
   treated as zero deviation or zero value. Record block, timestamp and oracle
   address for every read.
4. No oracle change, pool change or new floor is authorised by this document.

## R2 — Vault requirements (fresh verified deployment)

The current verified `EWBWhaleVault` at `0x7048…07529` has `tiersLocked = true`
and `lockCount = 0`, so a fresh deployment is required for new tiers. The fresh
contract must:

1. Validate each tier to the deployed numbering: **EPIC = 0, SUPER_RARE = 1,
   RARE = 2, STANDARD = 3**. For the three rights, reject any tier outside 0–3
   rather than silently pricing it as STANDARD; test that `tiers = [1,0,0]` gives
   22 / 315 / 315 ETH.
2. Reject duplicate token IDs in one `lockMintingRights` call. The verified source
   checks `tokenIdLocked` for all IDs before setting any, so `[x,x]` can count the
   same face twice. A fresh implementation must reject duplicates both within a
   call and across calls.
3. Enforce the **636 and 640 exclusion on-chain** (for the three fresh rights),
   not only in scripts. Test that both revert or are refused. The verified source
   has no such rule.
4. Check the token state before recording: a minted token must have the correct
   owner; an unminted token must have a verified unminted record. The verified
   source accepts any `(tokenContract, tokenId)` pair without `ownerOf` or existence
   check. Do not represent an unowned guessed ID as verified rights.
5. Enforce the total limit: `totalLockedFaceETH + faceETH <= TOTAL_CREDIT_ETH`
   (6,391 ETH), and a per-lock maximum; the verified source declares
   `TOTAL_CREDIT_ETH` but does not enforce it in `lockMintingRights`.
6. Require an explicit future expiry (or a recorded no-expiry decision) and a
   purpose; reject `expiresAt != 0 && expiresAt <= block.timestamp`. The verified
   source accepts `expiresAt == 0` as an indefinite lock.
7. Before unlocking or withdrawing a financed lock, consult the credit bridge's
   actual debt/lock record and refuse while debt is outstanding; do not swallow a
   failing bridge callback in `catch {}`. Before `revalueLock`, refuse a face
   below the bridge's required value. These are R-1/R-2 from the verified source.
8. Set the credit bridge deliberately: verify the bridge's `whaleVault()` points
   back to the fresh vault before accepting it; the verified `0x7048` vault points
   `creditBridge` and `deltaVault` at the unverified `0x6EF4…`, and
   `setCreditBridge` cannot be re-pointed once set.
9. Preserve `owner` as the agreed administrator **0xc82A59594560A3010F336ebe2e9CC4794DCD46cf**
   (or an explicitly approved ownership mechanism); the verified source has no
   `transferOwnership`.

## R3 — Collection mint enforcement

The collection `ExposedWallsBanksy` at `0x0c06…e3A4` is verified and is **not**
replaced. Its `mint`, `airdropList` and `airdropUser` do not read the vault;
`tokenPool` is private and non-enumerable, and `_random` selects an index from
the pool. Therefore:

1. Do not claim that locking a right prevents the collection from minting it. That
   is not enforced by the collection source.
2. Without replacing the collection, the available operational control is the
   collection owner's `setPaused(true)` (collection owner
   `0xCbe253E5363C13bff96974BDA6fA0cc25D949696`, not the 0xc82A admin), which
   stops public `mint`, plus an owner-only `airdropUser`/`airdropList` while
   paused. Those calls also choose random token IDs; no specific token ID can be
   selected.
3. If the owner requires lock-before-mint, the remediation must either (a) deploy
   and authorise a lock-aware mint wrapper/minter with the collection owner's
   agreement, or (b) accept that the collection's own mint cannot enforce the
   vault's lock. A new minter/collection change is a separate decision and is not
   authorised here.
4. Test the chosen path: public `mint` while unpaused, the paused state,
   `airdropUser`/`airdropList` onlyOwner, random token IDs from `Mint` events,
   and that no function returns or checks a vault lock. Any test claiming
   lock-before-mint must name the wrapper/minter, not the collection contract.

## R4 — ERC-6551 accounts and backing

1. Deploy `EWBTokenBoundAccount` and record the actual address, code, verified
   source and constructor. The recorded predicted implementation
   `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC` has **0 code bytes** at block
   `26672361`; it is not deployed and is not a verified account implementation.
2. Create, through the canonical registry
   `0x000000006551c19487814612e758FE06813775758` (code present), one account per
   **actual** fresh token ID once the implementation is deployed. Do not create
   accounts for guessed IDs; read the registry's returned account and its `token()`
   binding.
3. Fund each account separately with WETH: **22 / 315 / 315 WETH**, after its
   code exists. Read `WETH.balanceOf(account)` at a pinned block and confirm the
   exact amount and that the account has code. When code is empty print
   `Not deployed`, never zero backing.
4. WETH is 1:1 redeemable for ETH by `withdraw`, not USDC and not automatically
   withdrawable ETH. Do not pool the three balances or count the same WETH twice.
5. Read each account's WETH balance, code and owner evidence independently;
   never report the 652 ETH target as deposited until those reads confirm it.

## R5 — Required tests before signing

A test contract must prove, from a pinned Mainnet fork, that:

1. The valid pricing mechanism accepts all three agreed rights — **22, 315 and
   315 ETH** — with the reported source and block recorded; no threshold is
   weakened and the test fails if the floor is stale, zero or outside the chosen
   rule.
2. Rejection cases fail where they should: duplicate token IDs (`[x,x]`), a tier
   outside 0–3, 636 and 640, a token not owned/verified, an account with empty
   code, missing WETH, a reused WETH balance, a lock already financed, a lock with
   `expiresAt` in the past, and a total above `TOTAL_CREDIT_ETH`.
3. Debt protection: unlock and withdrawal are refused while the credit bridge
   records outstanding debt; `revalueLock` cannot reduce the face below the
   required amount; bridge callback failure is surfaced, not swallowed.
4. Collection mint tests show the actual collection behaviour: public mint while
   unpaused, paused state, owner-only airdrop, random token IDs and no vault
   check. If lock-before-mint is claimed, the test includes the named minter/
   wrapper or collection change, not an assumption about `ExposedWallsBanksy`.
5. Every read carries pinned block, timestamp, source contract, raw return and
   `read`/`Unavailable` status; no value is invented.

Run the tests on a Mainnet fork at a recorded block and record test names,
pass/fail, block and what is not covered.

## R6 — Signing gate

Only after R1–R5 pass and the owner reviews the exact Etherscan transactions:
record target, selector/function, arguments, value, chain ID 1, nonce, gas estimate,
expected address and post-signing reads. No transaction is to be signed until each
precondition is confirmed; no private key or seed phrase is shared. Until then the
status is **HOLD** and nothing has been deployed, signed, minted or transferred.
