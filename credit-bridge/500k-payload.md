# 500,000 USDC payload — full breakdown (credit bridge round 1)

Read at Ethereum Mainnet block **26,752,218**. Nothing here is signed or sent;
the bridge is not deployed yet (`credit-bridge/record.json` holds `address: null`).
This revision fixes the stress failure in the first draft: at the earlier
proposed 55% LTV the ceiling had only 8.61% of headroom, so a 10% valuation
decline pushed the ceiling below the $500,000 draw. The LTV is now set to
**7000 bps (70%)**, which keeps the ceiling above $500,000 until a **28.19%**
decline.

## 1. The amount

| Unit | Value |
| --- | --- |
| USDC | 500,000 |
| USDC base units (6 decimals) | `500000000000` |

## 2. What 500,000 USDC needs from the bridge

The bridge pays from the funding address against a vault lock; the ceiling is

`maxCreditUsdc = (faceETH × ethUsd / 1e18) × ltvBps / 10000`

| Read | Value at block 26,752,218 |
| --- | --- |
| `EWBGorillaOracle.getETHUSDPrice()` | `1578890000000000000000` ($1,578.90) |
| Lock 761 + 871 face | 630 ETH |
| Face in USD | `630 × 1,578.90 = $994,707` |
| LTV needed for 500,000 USDC at once | 5027 bps (`floor(994707 × 5026 / 10000) = 499,929.74`, `floor(994707 × 5027 / 10000) = 500,039.81`) |
| LTV to set (stress buffer) | **7000 bps** → ceiling `$696,294.90` (`696294900000` USDC units) |
| Break-even decline | `1 − 500000 / 696294.90 = **28.19%**` |
| Per-lock cap to set | ≥ `500000000000` (e.g. `500000000000` exact, or `1000000000000`) |
| Oracle floor | `getFloorPriceETH()` = 4.29 ETH, `manualFloorSetAt` 1,798,432,571, max age 604,800 s → **stale**, and 4.29 is far outside the ±5% deviation from the 315 ETH per-token face, so `setManualFloor(315e18)` must run first |
| Term | `dueAt = block.timestamp + termSeconds`; for a 730-day term set `63072000` |

### Stress test at 7000 bps (face $994,707 at $1,578.90 ETH)

| ETH/USD / valuation decline | Ceiling at 70% LTV | Covers $500,000? |
| --- | --- | --- |
| 0% | $696,295 | Yes |
| 5% | $661,480 | Yes |
| 10% | $626,665 | Yes |
| 20% | $557,036 | Yes |
| 25% | $522,221 | Yes |
| **28.19%** | **$500,000** | break-even |
| 30% | $487,406 | No |
| 50% | $348,147 | No |

**The 50% row cannot be covered by this lock at any LTV the contract allows.**
At a 50% decline the 630 ETH face is worth $497,353.50, which is already below
$500,000 before any LTV is applied; covering it would need at least 633.4 ETH
of face (500,000 / (1,578.90 × 0.5)) at 100% LTV. So 28.19% is the chosen
tolerance: 70% LTV is three times the 10% margin the 55% draft had, and the
bridge's hard maximum is 10000 bps.

**Covenant, not margin call.** `EWBCreditBridge` enforces the LTV only inside
`finance`. Nothing re-reads it afterwards and there is no margin call; after the
draw, keeping the ceiling above $500,000 on a falling ETH price is a contractual
covenant between the owner and the funding address, not a contract check.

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
| 2 | `B` | `setVault(V)` | the EWBWhaleVault holding lock 1 |
| 3 | `B` | `setOracle(0x5a82a37899219f58cBd21D7F1873554eb5A21bEe)` | must equal `V.oracle()` |
| 4 | `B` | `setUsdc(0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48)` | reads `decimals()` = 6 |
| 5 | `B` | `setFundingAddress(F)` | the USDC funding address |
| 6 | `B` | `setLtvBps(7000)` | fixes the stress result: ceiling $696,294.90, break-even decline 28.19% (55% was 8.61%) |
| 7 | `B` | `setMaxPerLockUsdc(500000000000)` | or `1000000000000` for $1m per lock |
| 8 | `B` | `setTermSeconds(63072000)` | 730 days; default is 31,536,000 (365 days) |
| 9 | `B` | `setMaxDeviationBps(500)` | optional; default is already 500 |
| 10 | USDC `0xA0b8…eB48` (from `F`) | `approve(B, 500000000000)` | signed by the funding address, not Ballet, unless F is Ballet |
| 11 | `B` | `finance(1, 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf, 500000000000)` | owner-only; the one call that moves USDC |

Configuration setters 2–9 revert `DebtOutstanding` once USDC is outstanding,
so they go before step 11.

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
`500000000000`, face 630 ETH / $994,707, floor and ETH/USD as read, max credit
`696294900000`, facility USDC before = `balanceOf(F)`, `dueAt = now + 63072000`.
It moves `500000000000` USDC from `F` to Ballet in the same transaction and
emits `Financed` and `RoundOpened`. It moves no ETH and no NFT; the 315 ETH
face is a valuation, not collateral. Aave is not involved.

## 5. Read-back after it mines

`round/index.html` (prefilled from `credit-bridge/record.json`) reads, at one
pinned block: `roundCount()` 1, `getRound(1)` (lockId 1, loanId 1, borrower
Ballet, principal `500000000000`, openedAt, state 1 Open), `getRoundValuation(1)`
(max credit `696294900000`), `getRoundReconciliation(1)` (zeros),
`roundProgress(1)` (steps 1–5 true, 6–7 false, 8 per the lock), `verifyLock(1)`,
`facilityUsdc()`, `nextRoundAllowed(1)`, `outstandingByLock(1)` =
`500000000000`, `canUnlock(1)` false, `loanSummary(1)`, `loanTerms(1)` with
`dueAt`.

## 6. Stress-check status

| Check | Status |
| --- | --- |
| Payload amount (500,000 USDC = `500000000000`) | correct |
| `finance` arguments vs ABI | match (`0xa1c62107`, lockId 1, Ballet, `500000000000`) |
| Coverage at stated LTV through a 28.19% decline | passes at 7000 bps |
| Coverage at a 50% decline | not reachable on a 630 ETH face at any LTV ≤ 100% (see §2) |
| Debt-release guard in bridge source | present (`beforeUnlock`, `beforeWithdraw`, `canUnlock`); vault integration unverified |
| Independent collateral valuation | unverified — the 630 ETH face is the vault's declared figure |
| Funded lender (500,000 USDC at `F` with allowance) | unconfirmed |
| Mainnet execution test | not run — bridge address is still empty |

## 7. What is not ready yet

- The bridge is not deployed; `V` (fresh vault with lock 1), `F` (funded with
  500,000 USDC) and `B` are unfilled in `credit-bridge/record.json`.
- Without 500,000 USDC at `F` and its allowance to `B`, `finance` reverts
  `InsufficientFacilityUsdc` / `UsdcTransferFailed`.
- Without `setManualFloor(315e18)` first, the legacy oracle path reverts
  `OracleFloorStale` (or `PriceDeviation` with the 4.29 ETH floor).
- Without `setLtvBps(7000)` (or another value ≥ 5027 with the chosen stress
  buffer), `finance` reverts `AboveLtv`.
- This is a payload breakdown, not a funding commitment.
