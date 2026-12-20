# Fresh token 315 ETH lock plan — two locks, 630 ETH total face

Read-only preparation, 2026-12-20. **Old lock records are not used here.** The two locks are for **fresh token IDs**, named in §2. Nothing is signed, sent, deployed or locked. Any value not read is `Unavailable`, never 0.

## 1. What is read now (block 26670877, 2026-12-20)

| Read | Value |
| --- | --- |
| EWB NFT collection `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4` `totalSupply()` | **681** |
| `balanceOf(owner wallet 0xc82A…46cf)` on the NFT | **18** |
| Verified vault `0x7048…7529` `tiersLocked()` | **true** (last verified read; tiers are frozen) |
| Verified vault `lockCount()` | **0** |
| Oracle `0x5A82…1bEe` `getFloorPriceETH()` | **4.29 ETH** (manual floor fresh at 2026-12-18 09:15:23 UTC) |
| Oracle `getETHUSDPrice()` | **1,549.54739297 USD** (block 26670863) |
| Oracle `ewbPool()` | zero address (last read) → TWAP floor reverts "Pool not set" |
| ERC-6551 implementation `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC` | **no code** — not deployed |
| ERC-6551 registry `0x0000…7758` | deployed; `account(...)` answers |

No fresh token appears on chain yet: `totalSupply()` is still 681 and the owner wallet holds 18 NFTs. After the fresh mint, the new token IDs are read from the collection's Mint logs (or from the owner's answer); do not assume or invent an ID.

## 2. The fresh tokens and what is needed from the owner

To prepare the signing package without inventing anything, name:

| Item | What to provide | Why |
| --- | --- | --- |
| Fresh token IDs | The two token IDs from the fresh mint — `<FRESH_TOKEN_ID_A>`, `<FRESH_TOKEN_ID_B>` | They are the arguments to `tokenTiers`, `lockMintingRights` and the ERC-6551 `account(...)` calls |
| Collection | `0x0c06…e3A4` unless the fresh tokens are on a new collection; if new, its address | The vault reads `ownerOf(tokenId)` on it and the ERC-6551 footer names it |
| Vault route | The verified vault `0x7048…7529`, the clone `0x7B9f…9A08`, or a fresh deployment (§4) | Each has a different tier and lock state |
| Expiry and purpose | `expiresAt` (a future timestamp, or 0 if the vault accepts no expiry) and the purpose string for each lock | Both are arguments of `lockMintingRights` |
| ERC-6551 | Whether ERC-6551 custody is retained; if so, deploy the implementation first (§5) | The implementation `0xCe3f…` has no code, so no account exists |
| USDC facility | The USDC funding address and the facility terms | The bridge pays USDC only from `fundingAddress`; no Circle address is wired anywhere |

## 3. The two 315 ETH locks: expected records

- Two independent locks, each on one fresh token ID, each with `faceETH` **315 ETH** (the vault's tier 0 / EPIC floor, as read in the verified vault's floor branches: 315, 22, 10, 1 ETH; `LTV_EPIC` 3,000 bps).
- Combined face **630 ETH**. The face is a recorded valuation, not ETH held: `lockMintingRights` is non-payable and no contract holds 315 ETH for a lock.
- At the oracle's ETH/USD read of 1,549.54739297 USD (block 26670863): one 315 ETH lock ≈ **488,107.43 USD**; two ≈ **976,214.86 USD**. This is arithmetic on the oracle price, not a USD balance and not USDC.

## 4. Which contract can record the fresh locks

| Route | What is read | What it means for fresh tokens |
| --- | --- | --- |
| Verified vault `0x7048…7529` | `tiersLocked()` **true**; `lockCount()` 0 | A fresh token ID that was never tiered reads `(tier 0, assigned false)` → `lockMintingRights` reverts `TierNotAssigned`. With tiers frozen, the owner cannot assign the fresh IDs to tier 0 on this vault. Read `tokenTiers(<FRESH_TOKEN_ID>)` and `tiersLocked()` before choosing this route; if the fresh IDs are already assigned tier 0 with `assigned true`, `lockMintingRights` can proceed (subject to the oracle check). |
| Clone `0x7B9f…9A08` | Unverified source; `lockCount()` 2; its tier floors read 0 → 315, 1 → 10, 2 → 22, other → 1 ETH; `tiersLocked()` read false earlier | The owner could `setTokenTiers([<FRESH_TOKEN_ID>], [0])` (each fresh ID to tier 0, 315 ETH) if tiers are unlocked and the owner is the clone's owner, then lock. Its source is unverified, so label every read as from the clone with no verified source. Its lock book already holds two records; it does not prove a 630 ETH cap on the clone. |
| Fresh deployment | Source not in the repository beyond the supplied ABI; the reconstruction `src/EWBWhaleVaultV2Reconstructed.sol` is not the original | Deploy, verify source on Etherscan/Sourcify, record the deployment address and owner, set the oracle, `setTokenTiers([<ID_A>, <ID_B>], [0, 0])` while tiers are unlocked, then `lockMintingRights` each; lock tiers only after both locks if the arrangement needs it. Do not call a reconstructed source the deployed source. |

Whichever route is chosen, the **oracle floor must be set within ±5% of the lock's per-token face** before the lock: for 315 ETH that is **299.25–330.75 ETH** (`SNAPSHOT_MAX_DEV_BPS` 500). The current manual floor is 4.29 ETH, which reverts `"MEV: price deviation >5%"`; only the oracle owner `0xc82A…46cf` can call `setManualFloor` on `0x5A82…1bEe`. If the check uses the batch average rather than per token, two fresh tokens at 315 ETH each give a 315 ETH average, so the same range applies. Do not call a manual floor proof of market value; it is the recorded valuation mechanism, and it stays fresh only `manualFloorMaxAge` seconds (last read: 7 days).

The TWAP path is not available until the oracle's `ewbPool()` is non-zero: it reads the zero address, so `getTWAPFloorExternal()` reverts "Pool not set"; `pendingPool()` `0x86cafd…897f` is queued and its timelock has elapsed — `executePool()` is the owner's, owner-only.

## 5. ERC-6551 for the fresh tokens

- The canonical registry is `0x000000006551c19487814612e58FE06813775758` on chain 1. Its `account(implementation, salt, chainId, tokenContract, tokenId)` returns the predicted address; it is a read, not a created account.
- The recorded implementation `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC` has **no code** at block 26670872, so any `account(...)` for the fresh IDs is just a predicted address with no code. `EWBTokenBoundAccount` must be deployed first (or a different implementation deployed and verified, with its address recorded), then `createAccount(implementation, salt, 1, NFT, <FRESH_TOKEN_ID>)` for each fresh ID, then read `token()` = `(1, NFT, freshId)`, `owner()` = the token holder, code and balances.
- If the fresh tokens are locked in the vault, their ERC-6551 accounts are separate: the vault's lock record names token IDs and records face; it does not move the token into the ERC-6551 account. The ERC-6551 ring-fence `EWBRingFence6551` is source only, not deployed; its `accountImplementation` and locks must be given addresses before it can record anything.
- No Circle contract is wired anywhere in this route: Circle issues USDC; it has no function in the vault, the oracle, the registry or the bridge. The USDC funding address is a separate configuration item.

## 6. Signing package checklist for the fresh locks

Before anything is signed:

1. Chain 1, the chosen vault address (verified, or clone labelled unverified, or the fresh deployment with verified source), the oracle `0x5A82…1bEe` and the two fresh token IDs.
2. The exact calls, in order: `setManualFloor` (if needed, within 299.25–330.75 ETH), `setTokenTiers([<ID_A>], [0])` and `setTokenTiers([<ID_B>], [0])` (only where tiers are unlocked), `lockMintingRights([<ID_A>], "<purpose A>", <expiresAt A>)`, `lockMintingRights([<ID_B>], "<purpose B>", <expiresAt B>)`.
3. The decoded payload for each call, the nonce, the gas estimate and the expected face: 315 ETH each, 630 ETH combined; the face is recorded, not held.
4. The withdrawal and release terms: on the verified vault `unlockMintingRights(lockId)` and `revalueLock(...)` are owner-only; no ERC-6551 account is involved. On the ERC-6551 ring-fence, `withdrawLock` is the stored holder's (it pays the lock's ERC-6551 account) and `release`, `seize`, `settleSeizure` are the owner's; `seize` is only after `expiresAt`.
5. The post-signing reads: `lockCount`, `getLock(newLockId)`, `tokenIdLocked(<ID>)`, `tokenIdToLockId(<ID>)`, `getVaultStats()`, and the receipt and block of each transaction.

Nothing is signed, sent or deployed here. The contract source of the verified vault is not in this repository; the supplied ABI describes its interface, not its verified source. Aave is not part of this plan.
