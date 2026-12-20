# Audit — ERC-6551 accounts pegged to USDC from Circle, two 315 ETH minting-rights locks

Read-only audit, prepared 2026-12-19. **Aave is not part of this deal** and is left out of every finding below: no Aave Pool, no aUSDC/borrowAllowance, no Aave reserve. Nothing is signed, sent, deployed or moved.

Subject: two new locks of **315 ETH face each** (630 ETH total) on the EWBWhaleVault, an **ERC-6551 token-bound account** per locked token, an oracle (Chainlink / EWGorillaOracle) valuation, and **USDC from Circle** as the peg/settlement asset.

## 1. Verdict

The ERC-6551 ring-fence source is sounder than `AUDIT-6551.md` says — its high findings H-2, H-3 and H-4 and M-1 were addressed in the current `contracts/EWBRingFence6551.sol`. It is still **not deployed**, the ERC-6551 implementation `0xCe3f…f0FC` still has no code, and the two predicted accounts have no code.

The **USDC-from-Circle peg is not in any contract and not established**. Circle issues USDC; it is not a lender and is not a party. There is no USDC liquidity in the vaults (owner wallet holds 1.324975 USDC; every EWB contract holds none) and no on-chain conversion from recorded ETH face to USDC. Without a USDC source, the two 315 ETH locks record 630 ETH of **face**, not 630 ETH of value available to lend and not USDC.

The two 315 ETH locks also **cannot be recorded on the verified vault today**: `tiersLocked()` is true, 636/640 are unassigned tier 0, and the oracle floor is 4.29 ETH, so `lockMintingRights` would revert `TierNotAssigned` (or, on a tiered token, `"MEV: price deviation >5%"`). A brand-new deployment or new token IDs change that only if the new vault's tier state and oracle floor are set and verified.

## 2. What is on chain and what is not

| Item | State |
| --- | --- |
| Verified vault `0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529` | `lockCount()` 0; `totalLockedFaceETH()` 0; `tiersLocked()` true; `tokenTiers(1)` = (8, true) → 1 ETH; `tokenTiers(636)` / `(640)` = (0, false) → `calculateFaceValue` reverts `TierNotAssigned(636)` / `(640)`; `lockMintingRights([636])` reverts `TierNotAssigned` |
| Clone `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08` | unverified source (no source published); `lockCount()` 2; `totalLockedFaceETH()` 630 ETH; `tokenTiers(636)` / `(640)` = (0, true); `tokenIdLocked` true; `tokenIdToLockId` 2; lock 1 `[636,640]` 630 ETH inactive, expires `1823701916`; lock 2 `[636,640]` 630 ETH active, no expiry; `tiersLocked()` false; ETH balance 0 |
| ERC-6551 implementation `0xCe3f…f0FC` | no code, nonce 0, 0 ETH — **not deployed** |
| Predicted ERC-6551 accounts for 636 / 640 (`0x58Ab…EbeF` / `0xcd4f…DC0A`) | no code, nonce 0, 0 ETH — **not deployed**; they were derived from `account(0xCe3f…, 0, 1, NFT 0x0c06…e3A4, tokenId)` |
| `EWBRingFence6551` | **source only, not deployed**; its `accountImplementation` is not recorded on chain because there is no fence address |
| Owner wallet `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` | 0.000193226908279146 ETH; 1.324975 USDC; 0 WETH; 0 aWETH |
| Oracle `0x5A82A37899219f58cBd21D7F1873554eb5A21bEe` at block 26667604 | owner `0xc82A…46cf`; `useManualFloor()` true; `manualFloorETH()` 4.29; `manualFloorSetAt()` 1797585323 (2026-12-18 09:15:23 UTC, age 37.87 h < 7 days); `getFloorPriceETH()` 4.29 ETH; `getFloorPriceUSD()` ~6,704.67 USD at `getETHUSDPrice()` 1,562.8601634; `ewbPool()` zero → `getTWAPFloorExternal()` reverts "Pool not set"; `MANUAL_FLOOR_MAX_DEVIATION_BPS()` 500; `chainlinkMaxAge()` 3600 |
| Vault credit bridge | `creditBridge()` `0x6EF4276FC86d0Bf3DCC0321eeA18fbe6400e9D41` — live, **no verified source**; the verified bridge `0xb4145e014A8338531f136FE73ECFed0dd452BA57` has 0 ETH and its immutable `whaleVault()` is `0x2E4C…2738D`, not the verified vault; V2 bridge `0x4e66…4d58` holds 0.03 ETH (last read, data.json block 26630146) with `whaleVault()` `0x6EF4…9D41` |

## 3. Findings

### High

**C-1 — "USDC pegged to 630 ETH face" has no USDC source and no contract.**
Circle issues USDC; it does not lend against a valuation, a royalty or a receivable (`docs/EWB-Circle-Request.md` §2 and §6). The supplied vault ABI has no USDC function and no lender record; `creditBridge()` points to an unverified contract. Every USDC balance read in the project is 1.324975 (owner wallet), 0 in each EWB contract and 0 in the ERC-6551 accounts. Unless Circle or another counterparty **funds USDC** into a named address under a written agreement (or a Circle Mint account mints USDC against USD 1:1), there is no USDC to peg and nothing to deliver.

- Required: name the USDC payer and the USDC custody address (owner wallet, a delegatee, or a new vault contract); record the USDC amount, the LTV and the price source; and prove the USDC exists at its address before describing the arrangement as a peg. A 1:1 USDC/USD peg is market behaviour, not a contract in this repository.

**C-2 — The verified vault cannot record the two 315 ETH locks as it stands.**
`tiersLocked()` is true, tokens 636 and 640 are tier 0 with `assigned` false, and `TierNotAssigned(636)/(640)` is what `calculateFaceValue` reverts. Even token 1 (tier 8, assigned true, 1 ETH) reverts on `lockMintingRights` with `"MEV: price deviation >5%"`, because the vault compares the batch average with the oracle floor (4.29 ETH) inside `SNAPSHOT_MAX_DEV_BPS` 500 (±5%). A 315 ETH lock needs the oracle floor in **299.25–330.75 ETH** when the lock is sent. Only the owner `0xc82A…46cf` can call `setManualFloor` on the oracle.

- Required: confirm the contract being used. On the verified `0x7048…` the owner has no on-chain way to lift `tiersLocked` in the ABI supplied (no unlock-tiers function is in the pasted ABI; the prototype had this issue), and `setTokenTiers` while locked is refused or not; on a **new deployment** the owner must set the tier for the two token IDs, keep tiers unlocked until after locking, set `setManualFloor` within ±5% of 315 ETH, then `lockMintingRights`. On the clone, tokens are already locked (`TokenIdAlreadyLocked`), and its source is unverified.

**C-3 — The ERC-6551 custody path is entirely undeployed, and the account is not a lien-protected escrow.**
The implementation has no code, so neither predicted account can be created with a working `execute`. `EWBRingFence6551` is not deployed. If the two 315 ETH locks are to be paid out to ERC-6551 accounts, the ERC-6551 registry `0x000000006551c19487814612e058FE06813775758` needs the implementation deployed and verified first, and then `createAccount` for both tokens.

- The account's owner is `ownerOf(tokenId)` at call time (`EWBTokenBoundAccount.owner()`), so **whoever holds the NFT can `execute` the account's ETH out**. A USDC lender looking at a locked NFT as collateral has no on-chain claim on the ERC-6551 account's ETH after a transfer of the NFT. The ring-fence's `withdrawLock` pays the account, and the fence records the holder at lock for who may trigger `withdrawLock`, but the current NFT holder controls the account. This must be disclosed to Circle or any lender, or the sale/transfer must be restricted while the USDC credit stands.

### Medium

**C-4 — The oracle may revert the lock and it was recently reset.**
The oracle floor is now 4.29 ETH (fresh at block 26667604: set 2026-12-18 09:15:23 UTC, age 37.87 h of the 7-day `manualFloorMaxAge`). A 630 ETH (two 315 ETH) batch against a 4.29 ETH oracle floor reverts the deviation check. The owner must set the manual floor to a value within 5% of 315 ETH (299.25–330.75) before both locks, and it stays fresh only 7 days; after that it reverts again unless reset. The TWAP path is unavailable: `ewbPool()` is the zero address, so `getTWAPFloorExternal()` reverts "Pool not set", and `pendingPool()` `0x86cafd…897f` is still awaiting the owner's `executePool()` after its 2-day timelock.

**C-5 — The ring-fence record and the vault's lock record are unrelated.**
`EWBRingFence6551.lock` records `faceETH` passed by the owner, with its own 630 ETH cap, and does not read the vault's `lockCount`, tiers or `faceETH`. The two 315 ETH locks on the vault and the two 315 ETH locks on the fence are two separate records, not one. Any lender must be told which contract's record it relies on, and the face figures must match by agreement, not by code. If the 630 ETH cap is to be the whole arrangement, both contracts must each record the 630 ETH; nothing enforces that `sum(fence locks) == sum(vault locks)`.

**C-6 — The fence's seizure pays the full face to one configured address, with no USDC debt accounting.**
`settleSeizure` pays `r.faceETH` once to `seizureRecipient`, which the owner sets to any non-zero address (including the owner). There is no USDC debt amount, no partial settlement, no lender identity and no repayment ledger in the contract. A lender's USDC claim is off-chain only. `seize` is onlyOwner and only after `expiresAt`; an unexpired lock cannot be seized by anyone.

**C-7 — `AUDIT-6551.md` is stale against the current fence source.**
The old audit's H-2 (release strands ETH), H-3 (withdrawLock gated on unreadable `ownerOf`), H-4 (forced ETH paid out), and M-1 (no reentrancy guard) are addressed in the current `EWBRingFence6551.sol`: `release` calls `_pay`; `withdrawLock` gates on the stored holder; `accountedETH` excludes forced ETH; and `nonReentrant` is present. H-1 is only partly fixed, and M-4 (Circle's lender entitlement) still stands. The old audit should be read with these corrections, not as the current state.

**C-8 — A released lock can never be locked again.**
`lock` reverts `AlreadyLocked` while `lockedAt != 0`, and `release` leaves `lockedAt` set. If the two 315 ETH locks are released, the same token IDs cannot be re-locked on the same fence.

### Low

- **L-5 — `lock` does not check that `accountImplementation` has code**, only that the returned account has code. The registry's ERC-1167 proxy has code even if the implementation is an EOA or empty; `token()` would then return empty and revert, or revert `NotBound`. A wrong implementation reverts the lock rather than silently creating an unusable account, but it should be verified before any ETH is sent to the account.
- **L-6 — File comment stale on 636/640.** The fence header says "EWB-Lock-Adapter excludes that pair … and that exclusion still stands on the other branch"; the project's standing rule is now that every discovered record is shown, 636/640 included. The comment describes another branch, not the current record.
- **L-7 — `lock` records any `(tokenContract, tokenId)`.** It reads `ownerOf` and needs it to return a non-zero holder; it does not require ERC-721 or that the token is from the EWB collection. The owner can record a typo permanently (`AlreadyLocked`), as M-2 in `AUDIT-6551.md` said.
- **L-8 — `withdrawLock` pays the account, not the wallet.** The lock's ETH goes to the ERC-6551 account, never to the owner wallet or the NFT holder's EOA; moving it out needs the holder's `execute(wallet, amount, "", 0)` from the account. If the account is not deployed, the ETH sent to it is inaccessible.
- **L-9 — No test covers `accountImplementation` with no code, a seizure by a non-owner, a zero `seizureRecipient`, or the 315 ETH case on a real fork.** `test/EWB6551.t.sol` covers WithdrawPaysERC6551AccountNotHolder, WithdrawOnlyStoredHolder, StoredHolderSurvivesUnreadableOwnerOf, LockRefusesUnreadableOwner, ReleasePaysAccountAndStrandsNothing, SeizeSettlesToConfiguredRecipient, SettleRequiresSeizure, ForcedEthIsNotPaidOut, ReceiveOnlyUpToLockedFace, ForkBothAccountsBind636And640 and ForkWithdrawReachesERC6551Account. They were not run here (no shell).

## 4. The arithmetic, kept as arithmetic

At oracle ETH/USD 1,562.8601634 USD (block 26667604) and USDC at its peg (USDC price 0.99995158 USD at the same block):

| Item | Value |
| --- | --- |
| Two 315 ETH locks — face | 630 ETH |
| 630 ETH at oracle ETH/USD | ≈ 984,601.90 USD |
| 630 ETH at `LTV_EPIC` 3,000 bps (the ABI's vault ladder) | 189 ETH |
| 189 ETH at oracle ETH/USD | ≈ 295,380.57 USD |
| USDC actually held in the project | 1.324975 USDC (owner wallet); 0 in each EWB contract; 0 in the predicted ERC-6551 accounts |
| ERC-6551 account balances | 0 ETH, 0 USDC; no code |

These are arithmetic on the ETH face and the oracle price, not a balance, not collateral, and not a USDC entitlement. The 630 ETH is a **recorded face**, not ETH deposited in the vault (verified vault holds 0 ETH; clone holds 0 ETH).

## 5. What would have to be true before this is a "USDC peg from Circle"

1. **Circle's role is recorded, not assumed.** `docs/EWB-Circle-Request.md` says Circle is not a party and cannot be asked to pay or create USDC against a valuation. If Circle is to provide USDC, the arrangement must be a written facility (or a Circle Mint account funding USDC 1:1 against USD), with the USDC amount, the rate, the term, the collateral, the borrower and the settlement account named.
2. **The USDC exists at a named address.** Read its balance at a pinned block; a dollar figure in a document is not liquidity.
3. **The ERC-6551 implementation and the fence are deployed and verified**, and the accounts for the two token IDs are created and read (`token()` must return `(1, NFT, tokenId)`).
4. **The vault's tier state and the oracle floor allow the locks.** Assign the tier, unlock `tiersLocked` (or use a fresh vault), set the manual floor within 5% of 315 ETH, then create the two locks.
5. **The ETH is deposited only if custody is intended.** `lockMintingRights` on the vault is non-payable: it records a face. The fence's `lock` records too; ETH reaches the ERC-6551 accounts only when someone transfers it to them, and `receive()` in the fence accepts ETH only up to `lockedFaceETH` (`accountedETH + msg.value <= lockedFaceETH`). The owner wallet holds 0.000193 ETH today.
6. **The seizure and repayment path is agreed.** The fence's `settleSeizure` pays the whole face once to `seizureRecipient` after `expiresAt`; there is no partial repayment, no USDC debt state, no lender claim on the ERC-6551 account, and no restriction on transferring the NFT while the USDC credit stands.

No code was deployed or called for this audit, and no transaction was prepared or sent. Aave is not in this deal.

## 5b. The round loop with Circle USDC, step by step

Circle is not a lender, so "looping" a round through Circle's USDC only works as an **off-chain credit line paid in Circle-issued USDC**, with the EWB contracts recording only the lock side. Nothing in the contracts records a round, a USDC loan, a repayment or a Circle entitlement.

| Round step | What happens | On chain today |
| --- | --- | --- |
| 1. Facility | Circle (or the USDC payer) agrees the round's USDC amount, rate, term and borrower; the USDC is sent by an ordinary ERC-20 transfer to a named address (owner wallet or a new credit contract) | No contract function does this; transfer is `USDC.transfer` from the payer's own address |
| 2. Draw | The borrower receives USDC at the named address; the two 315 ETH locks are recorded in the fence (and in the vault where tiered) against the two token IDs | Fence/vault record lock face only; no link to the USDC transfer, and no USDC debt is recorded |
| 3. Collateral proof | The two ERC-6551 accounts exist for the two tokens; any ETH paid into the fence is accounted ETH up to the 630 ETH cap and is paid to the ERC-6551 accounts | ERC-6551 implementation, accounts and fence are **not deployed**; a 315 ETH lock on the verified vault still reverts `TierNotAssigned` / `"MEV: price deviation >5%"` |
| 4. Repayment | The borrower sends USDC back to the payer with `USDC.transfer`; the amount and date are recorded off-chain or in a new contract | No EWB contract records repayment, interest, part-payment or a default |
| 5. Next round | The same two locks stay in place while the next round's USDC is advanced and repaid | Nothing prevents a second round's USDC being lent against the same lock: the fence has no debt or double-lending check |
| 6. Close-out / seizure | After `expiresAt`, the owner calls `seize`, then `settleSeizure` pays the lock's whole 315 ETH face once to `seizureRecipient` | No USDC amount, no partial settlement, no lender identity, and no check that a USDC debt is outstanding; a lender's claim on the ERC-6551 account's ETH after an NFT transfer is not secured |

So the loop is possible only as a written facility with a USDC payer; it is not a contract-enforced revolving credit line. A lender relying on the 630 ETH face must also require:
- the ERC-6551 implementation, its accounts and the fence to be deployed and verified first;
- the 315 ETH locks to be recorded in the fence (which sets `expiresAt` and pays the ERC-6551 accounts on release);
- a written undertaking covering repayment, default, seizure and NFT transfers, because the contracts do not hold that accounting.

## 6. Sources

- `EWBWhaleVaultV2/contracts/EWBRingFence6551.sol`, `contracts/EWBTokenBoundAccount.sol`, `AUDIT-6551.md` (with C-7 corrections), `AAVE-6551-PATH.md` (read for ERC-6551 facts only; its Aave route is out of this deal), `MINTING-RIGHTS-FACE.md`, `ERC6551-PREPARE.md`, `ERC6551-RINGFENCE.md` (further context), `AUDIT-AS-YOU-GO.md` entries A-05–A-13, and `EWB-Lock-Adapter/docs/EWB-Circle-Request.md`.
- Fresh reads at block 26667604 (2026-12-19 23:08:35 UTC): EWB Position Desk system-readiness page — owner wallet 1.324975 USDC, 0 WETH, 0 aWETH, 0 collateral/debt; oracle floor 4.29 ETH, set 1797585323, ETH/USD 1,562.8601634, USDC 0.99995158; reserves all active and not frozen.
- Earlier verified reads: block 26667599 owner ETH 0.000193226908279146 ETH; block 26666748–26666934 clone/vault/tier/lock and ERC-6551 implementation/account reads.
