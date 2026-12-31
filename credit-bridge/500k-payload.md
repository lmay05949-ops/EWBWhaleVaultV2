# 500,000 USDC payload — full breakdown (credit bridge round 1)

Read at Ethereum Mainnet block **26,752,218**. Nothing here is signed or sent;
the bridge is not deployed yet (`credit-bridge/record.json` holds `address: null`).

**Fix for the stress failure:** the payload keeps the proposed **55% LTV** and
adds collateral instead. The 630 ETH lock (761 + 871) only carried 8.61% of
headroom at 55%, so anyone valuing it 10% lower already exceeded the ceiling.
Locking **1,260 ETH of face — four Epic-tier rights at 315 ETH each** — raises
the 55% ceiling to **$1,094,177.70** and holds $500,000 through a **54.30%**
valuation decline, so every row of the stress table, 50% included, passes.

## 1. The amount

| Unit | Value |
| --- | --- |
| USDC | 500,000 |
| USDC base units (6 decimals) | `500000000000` |

## 2. Collateral needed at the proposed 55% LTV

The bridge pays from the funding address against the vault lock's face; the
ceiling is `maxCreditUsdc = (faceETH × ethUsd / 1e18) × ltvBps / 10000`.

| Read | Value at block 26,752,218 |
| --- | --- |
| `EWBGorillaOracle.getETHUSDPrice()` | `1578890000000000000000` ($1,578.90) |
| Epic tier floor per right | 315 ETH |
| Rights to lock | **4 × Epic = 1,260 ETH** (761, 871 and two more Epic-tier rights the owner names) |
| Face in USD | `1,260 × 1,578.90 = $1,989,414.00` |
| Ceiling at 55% LTV | `$1,094,177.70` (`1094177700000` USDC units) |
| Break-even decline | `1 − 500000 / 1094177.70 = **54.30%**` |
| Per-lock cap to set | ≥ `500000000000` (e.g. `500000000000` exact, or `1000000000000`) |
| Oracle floor | `getFloorPriceETH()` = 4.29 ETH, `manualFloorSetAt` 1,798,432,571, max age 604,800 s → **stale**, and 4.29 is outside the ±5% deviation from the 315 ETH per-token face, so `setManualFloor(315e18)` must run first |
| Term | `dueAt = block.timestamp + termSeconds`; for a 730-day term set `63072000` |

### Stress test at 55% LTV with 1,260 ETH (4 Epic rights)

| Valuation decline | Ceiling at 55% LTV | Covers $500,000? |
| --- | --- | --- |
| 0% | $1,094,178 | Yes |
| 5% | $1,039,469 | Yes |
| 10% | $984,760 | Yes |
| 20% | $875,342 | Yes |
| **50%** | **$547,089** | **Yes** |
| 54.30% | $500,000 | break-even |

For comparison, the 630 ETH lock at the same 55% LTV gives $547,089 at 0% and
breaks even at 8.61%; at 70% LTV on 630 ETH the break-even is 28.19% but the 50%
row still fails, because 630 ETH at half its price is only $497,353.50. Four
Epics is the smallest Epic-only addition that clears 50% at 55% LTV
(three Epics = 945 ETH → ceiling $820,633, break-even 39.07%).

**Which lock.** The bridge locks the face of the lock named in `finance`. A
lock that carries four tokens and 1,260 ETH face cannot be the two-token
630 ETH lock the Route One wrapper checks (`ids.length == 2`, `face == 630
ether`), so use a separate vault/lock for the bridge — its vault is set per
bridge with `setVault`, and the two routes stay independent.

**Covenant, not margin call.** `EWBCreditBridge` enforces the LTV only inside
`finance`. Nothing re-reads it afterwards and there is no margin call; keeping
the ceiling above $500,000 on a falling ETH price after the draw is a
contractual covenant, not a contract check.

Checks the bridge runs in `finance`, in order: paused false, borrower and
principal non-zero, all configuration set (`vault`, `oracle`, `usdc`,
`fundingAddress`, `ltvBps`, `maxPerLockUsdc`, `termSeconds`, `usdcDecimals`),
no open loan on the lock, previous round reconciled, lock active and not
expired with tokens and non-zero face, `vault.oracle() == oracle`, oracle floor
fresh and within `maxDeviationBps` (500), `principal ≤ maxCreditUsdc`,
`principal ≤ maxPerLockUsdc`, funding address USDC balance ≥ principal, the
`transferFrom(fundingAddress → borrower, principal)` lands exactly.

## 3. The transactions, in order (all from Ballet `0xc82A…46cf`)

| # | Target | Call | Notes |
| --- | --- | --- | --- |
| 0 | `EWBGorillaOracle 0x5a82…1bEe` | `setManualFloor(315e18)` | floor 315 ETH, fresh 604,800 s; do it close to the finance call |
| 1 | — | contract creation | `EWBCreditBridge`, no constructor args, data = `credit-bridge/build/creation.hex`; owner becomes Ballet; record the receipt address as `B` |
| 2 | the extra vault | `setTokenTiers([761,871,t3,t4],[0,0,0,0])`, then `lockMintingRights([761,871,t3,t4], purpose, lockExpiry)` | four Epic-tier rights; `t3`, `t4` are the two further token IDs the owner names; result: lock with face 1,260 ETH |
| 3 | `B` | `setVault(V)` | the EWBWhaleVault holding that 1,260 ETH lock |
| 4 | `B` | `setOracle(0x5a82a37899219f58cBd21D7F1873554eb5A21bEe)` | must equal `V.oracle()` |
| 5 | `B` | `setUsdc(0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48)` | reads `decimals()` = 6 |
| 6 | `B` | `setFundingAddress(F)` | the USDC funding address |
| 7 | `B` | `setLtvBps(5500)` | the proposed 55% LTV, now backed by 1,260 ETH of face |
| 8 | `B` | `setMaxPerLockUsdc(500000000000)` | or `1000000000000` for $1m per lock |
| 9 | `B` | `setTermSeconds(63072000)` | 730 days; default is 31,536,000 (365 days) |
| 10 | `B` | `setMaxDeviationBps(500)` | optional; default is already 500 |
| 11 | USDC `0xA0b8…eB48` (from `F`) | `approve(B, 500000000000)` | signed by the funding address, not Ballet, unless F is Ballet |
| 12 | `B` | `finance(1, 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf, 500000000000)` | owner-only; the one call that moves USDC |

Configuration setters 3–10 revert `DebtOutstanding` once USDC is outstanding,
so they go before step 12.

### `finance` calldata (fixed)

Selector `0xa1c62107`:

```
0xa1c62107
0000000000000000000000000000000000000000000000000000000000000001   lockId 1
000000000000000000000000c82a59594560a3010f336ebe2e9cc4794dcd46cf   borrower Ballet
000000000000000000000000000000000000000000000000000000746a528800   500000000000 USDC
```

## 4. What the call does

`finance` records loan 1 and round 1 (state Open): borrower Ballet, principal
`500000000000`, face 1,260 ETH / $1,989,414, floor and ETH/USD as read, max
credit `1094177700000`, facility USDC before = `balanceOf(F)`, `dueAt = now +
63072000`. It moves `500000000000` USDC from `F` to Ballet in the same
transaction and emits `Financed` and `RoundOpened`. It moves no ETH and no NFT;
the face is a valuation, not collateral. Aave is not involved.

## 5. Read-back after it mines

`round/index.html` (prefilled from `credit-bridge/record.json`) reads, at one
pinned block: `roundCount()` 1, `getRound(1)` (lockId 1, loanId 1, borrower
Ballet, principal `500000000000`, openedAt, state 1 Open), `getRoundValuation(1)`
(max credit `1094177700000`), `getRoundReconciliation(1)` (zeros),
`roundProgress(1)` (steps 1–5 true, 6–7 false, 8 per the lock), `verifyLock(1)`,
`facilityUsdc()`, `nextRoundAllowed(1)`, `outstandingByLock(1)` =
`500000000000`, `canUnlock(1)` false, `loanSummary(1)`, `loanTerms(1)` with
`dueAt`.

## 6. Stress-check status

| Check | Status |
| --- | --- |
| Payload amount (500,000 USDC = `500000000000`) | correct |
| `finance` arguments vs ABI | match (`0xa1c62107`, lockId 1, Ballet, `500000000000`) |
| Coverage at 55% LTV through 50% decline | passes with 1,260 ETH of face (4 Epic rights) |
| Debt-release guard in bridge source | present (`beforeUnlock`, `beforeWithdraw`, `canUnlock`); vault integration unverified |
| Independent collateral valuation | unverified — the 315 ETH per right is the tier floor |
| Additional rights (two further Epic token IDs) | to be named and locked by the owner |
| Funded lender (500,000 USDC at `F` with allowance) | unconfirmed |
| Mainnet execution test | not run — bridge address is still empty |

## 7. What is not ready yet

- The bridge is not deployed; `V` (the vault carrying the 1,260 ETH lock), `F`
  (funded with 500,000 USDC) and `B` are unfilled in
  `credit-bridge/record.json`.
- The two further Epic-tier rights are not yet named or locked; 761 and 871
  alone give only 630 ETH of face.
- Without 500,000 USDC at `F` and its allowance to `B`, `finance` reverts
  `InsufficientFacilityUsdc` / `UsdcTransferFailed`.
- Without `setManualFloor(315e18)` first, the legacy oracle path reverts
  `OracleFloorStale` (or `PriceDeviation` with the 4.29 ETH floor).
- This is a payload breakdown, not a funding commitment.
