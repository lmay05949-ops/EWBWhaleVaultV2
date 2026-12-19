# Proposed 48 ETH lock — go-live assessment (read-only)

2026-12-19. **Superseded in part:** the owner's plan is now two separate locks
of 22 ETH each (44 ETH total), one against token 636 and one against token 640;
the prepared transactions and the reads that block them are in
`44-ETH-TWO-LOCK-PLAN.md`. The readings below stay as recorded.

A read-only verification of the proposed 48 ETH lock in the EWB
structure for the Aave borrowing-readiness assessment. **No 48 ETH is counted as
Aave collateral here**: nothing is signed, approved, sent, borrowed, wrapped,
supplied or moved. Every read is from `https://ethereum-rpc.publicnode.com` at
the pinned blocks named; no wallet was connected and no key used.

## 0. The question answered

**Is the 48 ETH already locked in the ERC-6551 accounts, or still held in the EWB
wallet waiting to be locked?**

**It is not in the ERC-6551 accounts, and it is not in any EWB address read.**
At block `26666736` the ERC-6551 implementation `0xCe3f…f0FC` and both predicted
accounts — `0x58Ab…EbeF` for token 636 and `0xcd4f…DC0A` for token 640 — have
**no code** (`eth_getCode` `0x`), nonce 0 and 0 ETH: the accounts do not exist on
chain yet, so they cannot hold or lock the 48 ETH.

Nor is it in any other address the repository names:

| Address | ETH (block 26666736) | WETH |
| --- | --- | --- |
| Owner wallet (Ballet) `0xc82A…46cf` | 0.000193226908279146 | 0 |
| EWBWhaleVault `0x7048…7529` | 0 | 0 |
| EWBWhaleVaultV2 `0x7B9f…9A08` | 0 | 0 |
| EWBMintingRightsVault `0x2E4C…738D` | 0 | 0 |
| EWBCreditBridge `0xb414…BA57` | 0 | 0 |
| EWBDeltaNeutralVault `0x173e…C12D` | 0 | 0 |
| EWBRevenueRouter `0xC810…8C80` | 0 | 0 |
| CreditGateway `0x4483…E452` | 0 | 0 |
| Callback target `0x6EF4…9D41` | 0 | 0 |
| Older labels `0xCf19…534E`, `0x23eC…7BDA` | 0 | 0 |
| Creator `0x77a9…2ecC` | 0.000002 | 0 |
| V2 credit bridge `0x4e66…4d58` | 0.03 | 0 |
| 6551 implementation and both predicted accounts | 0 | 0 |

No address in the repository holds 48 ETH, and no file in it records "48 ETH".
At this block the 48 ETH is therefore **not on chain in any EWB address read
here: it is still waiting to be locked, in a wallet the repository does not
name**. The owner must give that wallet's address before the 48 ETH can be read,
and before it can be counted as collateral. This is a finding, not an inference
that the ETH does not exist.

## 1. The seven checks

| # | Check | Result at the pinned block |
| --- | --- | --- |
| 1 | Exact wallet or ERC-6551 account holding the 48 ETH | **Not found.** ERC-6551 implementation and both predicted accounts have code 0, nonce 0, 0 ETH; the owner wallet has 0.000193 ETH; every EWB contract has 0 ETH except V2's credit bridge at 0.03 ETH. The holder must be named by the owner. |
| 2 | Is the ETH wrapped into WETH? | **No.** `WETH.balanceOf` = 0 on the owner wallet, every EWB contract and both predicted 6551 accounts at block 26666736. |
| 3 | Is WETH supplied to Aave V3 as collateral? | **No.** `aEthWETH.balanceOf` (`0x4d5f…14E8`) = 0 on every address read; `Pool.getUserAccountData(account).collateral` = 0 on the owner wallet, the two vaults, every EWB contract and both predicted accounts. |
| 4 | Has the relevant account enabled WETH as collateral? | The **reserve** has collateral use enabled (`usageAsCollateralEnabled` true for WETH at block 26666744); Aave V3 has no per-account getter for that switch, and every account's collateral base reads 0, so no account has WETH posted as collateral today. |
| 5 | Current Aave WETH liquidation threshold and LTV | **8,400 bps (84%) liquidation threshold; 8,100 bps (81%) LTV**; bonus 10,500 bps (105%), factor 1,500 bps, collateral true, borrowing true, active true, frozen false (block 26666744, PoolDataProvider `0x0a16…bECD`). AaveOracle `getAssetPrice(WETH)` = **$1,541.68647856** (raw `0x23e52ae0b0`). |
| 6 | Resulting available borrowing capacity and health factor | **Today: $0.00 base capacity, health factor ∞ (no debt)** on every account. If the 48 ETH were wrapped to WETH and supplied on an account with no other position, at the block 26666744 reads: collateral **$74,000.95** (`7,400,095,097,088` base); **AVAILABLE BORROWING CAPACITY $59,940.77** (`5,994,077,028,641` base at LTV 8100 bps); health factor ∞ with no debt, and **≈ 12.43** after a 5,000 USDC draw (`499,975,790,000` base at USDC $0.99995158). This is a projection from the pinned reads, not an executed supply. |
| 7 | Ring-fence, withdrawal restriction or competing claim | The ERC-6551 ETH ring-fence `EWBRingFence6551` is **not deployed** (optional, no address in the deployment plan) and the 48 ETH is not in any EWB contract, so no ring-fence or withdrawal restriction attaches to it today. On the deployed V2 clone there are **two recorded lock records, each naming the same token IDs 636 and 640 with a 630 ETH face**: lock 1 active false (expiresAt 1823701916, purpose "WhaleVault Protocol Collateral Lock"), lock 2 active true (no expiry, purpose "EWB-V2-Epic-Collateral"); `totalLockedFaceETH()` reads 630 ETH while the two stored faces sum to 1,260 ETH. They are **recorded faces, not ETH held** — the clone's ETH balance is 0. |

Reads for rows 1–3: block `26666736` (2026-12-19T20:14:23Z). Row 5–6 prices and
configuration: block `26666744` (2026-12-19T20:15:59Z). `ownerOf(636)` and
`ownerOf(640)` both read `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` at block
`26666748`; the canonical registry's `account(0xCe3f…f0FC, salt 0, chain 1, NFT
0x0c06…e3A4, 636)` reads `0x58Ab7d66c4d560570EB03C7eC252192CD91bEbeF` and for
640 reads `0xcd4f5D9879Cbc9ad4F7350Cc81BFE42b6033DC0A`, matching the predictions.

## 2. Actual collateral balance, capacity and health factor

At block 26666736, for the owner wallet, the minting-rights vault, the delta
vault, every EWB contract and both predicted ERC-6551 accounts:

| Read | Value |
| --- | --- |
| `getUserAccountData.collateralBase` | 0 (Aave base currency, 8 decimals) |
| `getUserAccountData.debtBase` | 0 |
| `getUserAccountData.availableBorrowsBase` | 0 |
| `getUserAccountData.currentLiquidationThreshold` | 0 bps |
| `getUserAccountData.ltv` | 0 bps |
| `getUserAccountData.healthFactor` | `2^256 − 1` (∞, no debt) |
| `aEthWETH.balanceOf` | 0 |
| `WETH.balanceOf` | 0 |
| WETH variable-debt `balanceOf` | 0 |

So the **actual** Aave collateral balance is **0**, the actual borrowing
capacity is **0**, and the health factor is **∞** — because nothing is supplied
and no debt is open.

## 3. The 48 ETH projection, and its limits

The projection uses one pinned block, one price and no interest:

- 48 ETH × AaveOracle WETH price $1,541.68647856 = **$74,000.95097088** collateral
  if all 48 are wrapped to WETH and supplied as WETH.
- At the reserve's LTV of 8,100 bps: **$59,940.77028641** borrowing capacity.
- At the reserve's liquidation threshold of 8,400 bps: a liquidation cover of
  **$62,160.79881553**; a 5,000 USDC draw (USDC at $0.99995158) projects a
  health factor of **12.4328**.
- With no other debt, the health factor with all 48 supplied is ∞ until a
  borrow is made. The 1.5 project floor would limit the draw to about
  $41,440.53 of that cover, below the LTV cap.

These are arithmetic from the block 26666744 reads, not a state of the chain.
They assume: the 48 ETH is real and on Ethereum Mainnet; it is wrapped to WETH in
full; it is supplied from an Aave account that already has credit delegation if
a delegatee is to borrow (section 7's gate 4); and no other collateral, debt,
interest or fee exists. They do not model interest accrual, which only moves the
health factor down over time.

## 4. What must happen before the 48 ETH can be counted (not done here)

1. Name the wallet that holds the 48 ETH and read its balance at a pinned block.
2. Wrap the ETH to WETH (owner's transaction; not done).
3. Get the ERC-6551 implementation deployed and the two accounts created, or
   supply from the named Aave account: the ERC-6551 accounts do not exist yet
   (code 0 at block 26666736).
4. Supply the WETH to the Aave V3 Pool from that account (aEthWETH would then
   be non-zero and `getUserAccountData.collateral` > 0).
5. If a delegatee is to borrow, `approveDelegation(delegatee, amount)` on the
   USDC variable-debt token from the same account (gate 4).
6. Re-read the pinned block and replace every 0 above with the actual read.

Locking the 48 ETH **as ETH** does not make it Aave collateral. The ERC-6551
ETH ring-fence holds ETH only ("no WETH, no USDC path", `ERC6551-RINGFENCE.md`
§5), so the 48 ETH would still need the wrap → approve → supply sequence from
the account. Locking ETH in a vault whose recorded face is 630 ETH also does not
fund it: the V2 clone's two recorded locks have 0 ETH behind them today.

## 5. Limits

- Read-only: no transaction was built, signed, sent or confirmed; no wallet was
  connected; no key or seed phrase was used.
- Nothing was borrowed, moved, wrapped or supplied. No private key or approval
  was requested.
- Every read above is a node answer at the named pinned block, or a projection
  from those answers; the projection is not a chain state.
- A read that failed is shown as unavailable, not as zero.
