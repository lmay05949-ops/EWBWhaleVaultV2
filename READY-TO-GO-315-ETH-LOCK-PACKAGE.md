# Ready-to-go signing package — two fresh 315 ETH minting-right locks

Prepared 2026-12-20. Read-only: **nothing is signed, sent, deployed or locked by this package.** Every value is either a read (with its block) or explicitly marked as still supplied by the owner. Nothing unsupplied is filled in.

## 1. Live reads just taken (chain 1, `https://ethereum-rpc.publicnode.com`)

| Read | Value | Block |
| --- | --- | --- |
| Owner wallet `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` `eth_getBalance` | **0.038080306908279146 ETH** | 26677347 |
| Owner wallet `eth_getTransactionCount` | **685** | 26677347 |
| `eth_gasPrice` | 70,337,161 wei (0.070337161 gwei) | 26677350 |
| Latest block `baseFeePerGas` | 70,337,143 wei | 26677350 |
| `eth_maxPriorityFeePerGas` | 18 wei (very small; read it again before signing) | 26677350 |
| NFT collection `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4` `totalSupply()` | **681** | 26677348 |
| NFT `balanceOf(owner wallet)` | **18** | 26677348 |

The ETH read covers roughly 541.4 million gas at the 70,337,161 wei gas price (0.03808 ETH ÷ 0.070337161 gwei), so the wallet has room for the sign-panel calls **at that gas price**; if the gas price rises, the gas room falls. `eth_maxPriorityFeePerGas` reads only 18 wei, so do not rely on that tip read alone.

**Top-up re-read (after the top-up request):** at block **26677355** the owner wallet still reads **0.038080306908279146 ETH** and nonce **685** — no top-up has appeared on chain yet and no transaction has left the wallet. `eth_gasPrice` read 64,815,724 wei then, which covers about **587.5 million gas** at that price. The wallet is funded for the calls at the current gas price, but the top-up itself is not yet visible on chain; re-read before signing.

## 2. What is still not supplied (the locks cannot be encoded without these)

| Item | Needed for | Status |
| --- | --- | --- |
| The two **fresh token IDs** (`<FRESH_TOKEN_ID_A>`, `<FRESH_TOKEN_ID_B>`) | `setTokenTiers`, `lockMintingRights`, ERC-6551 `account(...)` | **Not available** — `totalSupply()` is still 681 and the owner wallet holds 18, so the fresh tokens have not been minted (or the mint is not yet read) |
| Vault route: verified `0x7048…07529`, clone `0x7B9f…9A08` (unverified source) or fresh deployment | Tier state and lock record | **Blocked on the verified vault** — last verified reads: `tiersLocked()` **true**, `lockCount()` 0; a fresh unassigned ID reads `(tier 0, assigned false)` and `lockMintingRights` reverts `TierNotAssigned`. The clone's source is unverified; a fresh deployment needs verified source (the reconstruction is not the original) |
| Oracle manual floor within ±5% of 315 ETH (**299.25–330.75 ETH**) | `lockMintingRights` price-deviation check | **Not met** — last oracle read `getFloorPriceETH()` = 4.29 ETH (manual floor set 2026-12-18 09:15:23 UTC, max age 604800 s, readable only by the oracle owner `0xc82A…46cf` via `setManualFloor` on `0x5A82…1bEe`); 4.29 ETH reverts `"MEV: price deviation >5%"` |
| `expiresAt` and purpose string for each lock | `lockMintingRights` arguments | **Not supplied** |
| `implementation`, `salt` and the canonical registry account for ERC-6551 | `account(implementation, salt, 1, NFT, <ID>)` | **Not supplied**; the recorded implementation `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC` had **no code** at block 26670872, and `EWBTokenBoundAccount` is not deployed |
| USDC funding address (only if the credit bridge route is intended) | `EWBCreditBridge` funding config | **Not supplied** — no Circle address is wired anywhere; Aave is excluded |

## 3. Lock first, then deploy the ERC-6551 (owner-confirmed order)

Before any signing the owner confirms the route: **the lock first, the ERC-6551 implementation deployment after**. Nothing is signed, sent or deployed by this package. The order and its consequences:

### 3a. The two token IDs the fence plan locks: 636 and 640

- `EWBWhaleVaultV2/ERC6551-PREPARE.md` and `AUDIT-ERC6551-CIRCLE-USDC-PEG.md` use **636 and 640** as the constructor arguments (not constants); they are already minted and both `ownerOf` read `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` (`THREE-RIGHT-ERC6551-CHECKLIST.md` §1, block 26672361). Deciding to lock them reverses the earlier `EWB-Lock-Adapter` exclusion of 636/640; record that as a change of decision.
- They are not the fresh, unminted rights of the other plan (three rights, 22 / 315 / 315 WETH). The two plans do not mix: confirming the 315 + 315 = **630 ETH** fence pair is 636/640.
- A fresh token ID cannot be chosen in advance: the collection's mint picks a random token from the remaining 9,319 (`tokenPool` is private and not enumerable; `mint`, `airdropList` and `airdropUser` do not check the vault or any lock). So a "lock first" for a *fresh* token needs its ID read from the Mint logs after the mint; for 636/640 the IDs are already known.
- **Token 777 is not minted** (read: `ownerOf(777)` on the collection reverts `ERC721: owner query for nonexistent token`; `totalSupply()` 681 at block 26677561). So "777" can be a name only — no ring-fence lock on token 777 can be recorded until it is minted; the fence takes any token ID as an argument and does not read a chosen ID.

### 3b. Per-token lock before ERC-6551 — what can and cannot be signed first

**On the fresh `EWBWhaleVaultFresh` (§3c), the per-right lock that needs no ERC-6551 account is `reserveRight`:**

- `reserveRight(uint8 tier, string purpose, uint256 expiresAt)` — owner-only (`0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`), one call per right: tier 1 (SUPER_RARE, 22 ETH), tier 0 (EPIC, 315 ETH) and tier 0 (EPIC, 315 ETH). It takes no token ID and does not read the collection, any ERC-6551 account or its code; it records only a lock with its face from the tier (22 / 315 / 315 ETH), checked against `oracle.getTierFloorETH(tier)` within ±5 % of that face, the terms, the 700 ETH per-lock maximum and the 6,391 ETH `TOTAL_CREDIT_ETH`. Read `lockCount()` before and after; the new lock IDs are `++lockCount`.
- **After the token is minted and its ERC-6551 account exists,** `bindRight(uint256 lockId, uint256 tokenId)` (owner-only) binds each reserved right to its actual token ID, one call per token. This is the step that reads the ERC-6551 account: `_boundAccount` requires `accountImplementation.code.length != 0`, the registry account has code and its `token()` = `(1, 0x0c06…e3A4, tokenId)`, and `_requireBacking` reads `WETH.balanceOf(account)` ≥ that right's own 22 / 315 / 315 WETH. The token must be minted, held by `0xc82A…46cf`, carry the lock's tier, not be 636 or 640, and not already be locked. Read `ownerOf(tokenId)` for the actual ID — no guessed ID.
- **`lockMintingRights(uint256[] tokenIds, string purpose, uint256 expiresAt)` is the one-step route, and it needs the ERC-6551 account already deployed and backed:** it calls `_recordToken` → `_boundAccount` + `_requireBacking`, so it can only run after the ERC-6551 implementation and the accounts exist and hold the WETH. It can be signed per token as `lockMintingRights([<ID>], "<purpose>", <expiresAt>)`, but not "before ERC-6551".

**Caveat — the fresh vault deployment itself needs the ERC-6551 implementation code:** `EWBWhaleVaultFresh`'s constructor is `(address oracle_, address accountImplementation_)` and reverts `AccountImplementationNotDeployed` when `accountImplementation_.code.length == 0`. So if the per-right lock is to run on the fresh vault, the ERC-6551 implementation must be deployed before the *vault* deployment (though not before `reserveRight` once the vault exists). No vault deployment or implementation address is supplied yet.

**On the already-deployed verified vault `0x7048…07529`** (its interface has no `reserveRight`): `lockMintingRights([<ID>], "<purpose>", <expiresAt>)` is one call per token, but it reverts `TierNotAssigned` today because `tiersLocked()` is true and 636/640 read `(tier 0, assigned false)`, and the oracle floor read 4.29 ETH is outside the ±5 % band. On the clone `0x7B9f…9A08` (unverified source) both 636 and 640 are `tokenIdLocked`, so a fresh lock reverts `TokenIdAlreadyLocked`.

**The first per-token transactions (unsigned here; I cannot sign or broadcast):**

- Fresh vault route: `reserveRight(1, "<PURPOSE_1>", <EXPIRES_1>)`, `reserveRight(0, "<PURPOSE_2>", <EXPIRES_2>)`, `reserveRight(0, "<PURPOSE_3>", <EXPIRES_3>)` — then, after minting and WETH backing, `bindRight(<LOCK_1>, <ID_1>)` etc.
- Existing vault route: `setTokenTiers([<ID_A>], [<TIER_A>])` only where `tiersLocked()` is false, `setManualFloor` within the face band, then `lockMintingRights([<ID_A>], "<purpose>", <expiresAt>)` and `([<ID_B>], "<purpose>", <expiresAt>)`.
- The oracle floor read is 4.29 ETH: outside ±5 % of 315 ETH (299.25–330.75) and outside ±5 % of 22 ETH (20.9–23.1), so `setManualFloor` (owner `0xc82A…46cf`, on `0x5A82…1bEe`) must set a floor in the right's band first. `reserveRight` reads the tier floor, so the per-tier oracle the fresh vault is constructed with must be given and read.
- ERC-6551 deployment comes after the reserve: only then `createAccount(implementation, salt, 1, 0x0c06…e3A4, <ID>)` per token, read `token()`, `owner()`, code, and fund each account with its own 22 / 315 / 315 WETH. The recorded predicted implementation `0xCe3f…f0FC` was nonce 685; the owner-wallet nonce read 685 at block 26677355, so any earlier transaction from `0xc82A…` (a reserve or lock) changes the predicted implementation and account addresses — re-derive them before `createAccount`.

### 3c. The vault lock routes (summary)

- The **fresh `EWBWhaleVaultFresh`** is the only source route with a per-right lock that needs no ERC-6551 account: `reserveRight` per right (§3b). Its constructor needs an ERC-6551 implementation address with code, so the implementation deployment precedes the fresh vault deployment, not `reserveRight`.
- The **verified deployed vault `0x7048…07529`** has no `reserveRight`; its `lockMintingRights([id], purpose, expiresAt)` is per token but reverts `TierNotAssigned` today (tiers locked, 636/640 unassigned) and the oracle floor 4.29 ETH is out of band. A fresh verified deployment is needed, or the clone.
- The **clone `0x7B9f…9A08`** (unverified source, owner `0xc82A…`, `tiersLocked()` false) has 636 and 640 already `tokenIdLocked` in its two lock records (630 ETH face each), so a fresh lock reverts `TokenIdAlreadyLocked`.
- The **fence `EWBRingFence6551`** is not deployed and its constructor takes `(accountImplementation, owner, salt)`; its lock is a separate record (ETH only, 630 ETH cap) and is not a substitute for the vault lock.

### 3d. Then deploy the ERC-6551 implementation — after the lock, and its predicted address changes

- The recorded predicted implementation `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC` was derived from deployment-wallet nonce **685** (read: `eth_getTransactionCount(0xc82A…46cf)` = **685** at blocks 26677347 and 26677355) with no constructor arguments. **No code** was there: `Not deployed`.
- Because the lock transactions come first from the same owner wallet, they consume nonces, so the implementation deploys at the predicted address for a **later nonce**, not `0xCe3f…`. Re-derive it after the lock transactions: read the nonce again, predict `create(nonce)`/`create2` address or deploy with `forge create` (see `ERC6551-PREPARE.md` §0), and record the actual deployed address. The earlier predicted accounts for 636/640 (`0x58Ab7d66c4d560570EB03C7eC252192CD91bEbeF`, `0xcd4f5D9879Cbc9ad4F7350Cc81BFE42b6033DC0A`) were computed with `0xCe3f…` + salt 0, so they change too.
- After the deployment, `createAccount(implementation, salt, 1, 0x0c06…e3A4, 636)` and `(…, 640)` through the canonical registry `0x000000006551C19487814612E58FE06813775758`; read `token()` = `(1, 0x0c06…e3A4, id)`, `owner()`, code, and `WETH.balanceOf` for each.
- Account creation order (EIP-6551 ownership cycle): create the account while the token is still held by the EOA, set the signer (`setSigner(EOA)`) while the token is still with the EOA, and only then transfer the token into the account.

### 3e. Backing after the accounts exist

- The fence's asset is ETH, not WETH and no USDC: ETH sent by the two tokens' owner into the fence is accepted only while `accountedETH + value <= lockedFaceETH` (630 ETH); `withdrawLock` (holder) and `release` (owner) pay the lock's ERC-6551 account; forced ETH is never paid as face.
- Under the separate three-right WETH policy (`LOCK-AND-MINT-PROMPT.md`), each right's own WETH backing is read from its own ERC-6551 account (22 / 315 / 315 WETH, canonical WETH `0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2`, 1:1 ETH peg) before its mint is allowed; WETH is not redeemable ETH and not USDC, and is never pooled or reused across rights.

## 4. Expected records (not balances, not USDC)

- Each lock: **315 ETH** recorded `faceETH`, tier 0 (from the verified vault's floor branches read earlier: 315, 22, 10, 1 ETH).
- Two locks: **630 ETH** combined face. `lockMintingRights` is non-payable — the 315 ETH is a recorded valuation, not ETH held by any contract or a USD/USDC balance.
- At the oracle ETH/USD read of 1,549.54739297 USD, one 315 ETH face ≈ 488,107.43 USD and two ≈ 976,214.86 USD — arithmetic on that oracle read, not USDC.

## 5. Terms to record after signing

- Withdrawal / release: on the verified vault `unlockMintingRights(lockId)` and `revalueLock(...)` are owner-only (no ERC-6551 account is involved). On the ERC-6551 ring-fence, `withdrawLock` is the stored holder's (it pays the lock's ERC-6551 account), `release`, `seize` and `settleSeizure` are the owner's, and `seize` applies only after `expiresAt`.
- Receipt reads after each transaction: sender, nonce (the 685 read above is the next nonce before any of these sends), gas used, status, block and the post-signing reads above.

Nothing in this package is a transaction. Sign only after confirming the §2 inputs; no deployment is authorized by this document.
