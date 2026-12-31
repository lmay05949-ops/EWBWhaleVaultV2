# 500,000 USDC payload — full breakdown (credit bridge round 1)

Read at Ethereum Mainnet block **26,752,218**. Nothing here is signed or sent;
the bridge is not deployed yet (`credit-bridge/record.json` holds `address: null`).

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
| LTV needed for 500,000 USDC | 5027 bps: `floor(994707 × 5026 / 10000) = 499,929.74`, `floor(994707 × 5027 / 10000) = 500,039.81` |
| LTV to set (with buffer) | **5500 bps** → max credit `547,088.85 USDC` (`547088850000`) |
| Per-lock cap to set | ≥ `500000000000` (e.g. `500000000000` exact, or `1000000000000`) |
| Oracle floor | `getFloorPriceETH()` = 4.29 ETH, `manualFloorSetAt` 1,798,432,571, max age 604,800 s → **stale**, and 4.29 is far outside the ±5% deviation from the 315 ETH per-token face, so `setManualFloor(315e18)` must run first |
| Term | `dueAt = block.timestamp + termSeconds`; for a 730-day term set `63072000` |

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
| 6 | `B` | `setLtvBps(5500)` | 5027 is the bare minimum; 55% leaves $47,088.85 of headroom over 500,000 |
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
`547088850000`, facility USDC before = `balanceOf(F)`, `dueAt = now + 63072000`.
It moves `500000000000` USDC from `F` to Ballet in the same transaction and
emits `Financed` and `RoundOpened`. It moves no ETH and no NFT; the 315 ETH
face is a valuation, not collateral. Aave is not involved.

## 5. Read-back after it mines

`round/index.html` (prefilled from `credit-bridge/record.json`) reads, at one
pinned block: `roundCount()` 1, `getRound(1)` (lockId 1, loanId 1, borrower
Ballet, principal `500000000000`, openedAt, state 1 Open), `getRoundValuation(1)`,
`getRoundReconciliation(1)` (zeros), `roundProgress(1)` (steps 1–5 true, 6–7
false, 8 per the lock), `verifyLock(1)`, `facilityUsdc()`, `nextRoundAllowed(1)`,
`outstandingByLock(1)` = `500000000000`, `canUnlock(1)` false, `loanSummary(1)`,
`loanTerms(1)` with `dueAt`.

## 6. What is not ready yet

- The bridge is not deployed; `V` (fresh vault with lock 1), `F` (funded with
  500,000 USDC) and `B` are unfilled in `credit-bridge/record.json`.
- Without 500,000 USDC at `F` and its allowance to `B`, `finance` reverts
  `InsufficientFacilityUsdc` / `UsdcTransferFailed`.
- Without `setManualFloor(315e18)` first, the legacy oracle path reverts
  `OracleFloorStale` (or `PriceDeviation` with the 4.29 ETH floor).
- This is a payload breakdown, not a funding commitment.
