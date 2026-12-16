# Leverage in the ecosystem, and the floor that backs it

Read-only explanation, 2026-12-16. Every figure is a read already recorded in
`EWB-Lock-Adapter` or this repository; no code was deployed or called.

## 1. Where the leverage comes from

Leverage here is the **credit line drawn against a recorded face**, and the face
is priced from **the floor** of the token's tier — not from ETH held.

| Step | Rule | On the recorded 630 ETH face |
| --- | --- | --- |
| The face | per-tier floor × 1 ether: STANDARD 1, RARE 10, SUPER_RARE 22, EPIC 315 ETH | 2 × 315 = 630 ETH (V2: 2 locks, 630 ETH face) |
| The credit line | face × min(tier LTV, bridge `ltvBps` 3000) / 10,000 | 630 × 0.30 = **189 WETH** next to the bridge; per tier: 50.4 / 94.5 / 189 / 157.5 ETH for standard / rare / epic / super rare |
| Aave's own cap | WETH collateral × LTV 8,100 bps | 189 × 0.81 = 153.09 ETH at full LTV |
| The vault's floor | debt ≤ collateral × LT 8,400 / `MIN_HEALTH_FACTOR` 1.5 | 189 × 0.84 / 1.5 = **105.84 ETH** of debt |

So the leverage is the gap between the floor-priced face and the debt Aave would
carry against it: at 3,000 bps on the face, and at the 1.5 health floor,
**105.84 ETH of debt against a 630 ETH recorded face**. That is a **design
maximum**, not a balance and not borrowing authority.

**Not established as usable credit.** The 189 WETH line is not operational credit
and the delegatee `0x2E4C…2738D` cannot draw it today: all six recorded
`borrowAllowance` rows read 0, collateral reads 0 on the three EWB accounts, and
the deployed `EWBMintingRightsVault.borrowUSDC` passes
`onBehalfOf = address(this)`, not a delegator — so no delegation is consulted on
that path. Resolve the `onBehalfOf` mismatch and take the three readings in
`ONBEHALFOF-AND-CREDIT-AUDIT-FIX.md` before authorising any borrowing
allowance.

## 2. The floor that backs it

The floor is the oracle's price, and it is read from `0x5A82…1bEe`:

| Floor parameter | Read |
| --- | --- |
| `useManualFloor()` | true |
| `manualFloorETH()` | 11 ETH |
| `manualFloorSetAt()` / `manualFloorMaxAge()` | 1796583227 / 604800 sec |
| `chainlinkMaxAge()` | 3600 sec |
| `MANUAL_FLOOR_MAX_DEVIATION_BPS()` | 500 (±5% from the TWAP) |
| `twapWindow()` / `MAX_MANUAL_FLOOR_NO_TWAP()` | 2592000 sec / 50 ETH |
| `ewbPool()` | the zero address — so `getTWAPFloorExternal()` reverts `Pool not set` |
| `getFloorPriceETH()` / `getFloorPriceUSD()` | unavailable today |
| `getETHUSDPrice()` | 1,444.25 (18 decimals) |

The face is fixed when a lock is created and does not move afterwards; only
`revalueLock` (owner-only) changes it. The USD value is not a re-mark of the
face: it prices the same ETH figure at the hour's ETH/USD rate. There is no
working tier floor on this build: `TIER_FLOOR_*` and `calculateFaceValue([1])`
revert, so an assigned token's face cannot be reproduced from the ABI alone.

## 3. Who is the "floor trader"?

**No floor trader exists in the record.** There is no trading desk, no swap
function and no trader role in either repository:

- The roles are: `owner()` `0xc82A…46cf` (owner across the oracle, vaults and
  bridge), the `operator` (pool functions `seize`, `sweep`), the `delegator`
  (`onlyDelegator` on `release`) and the `delegatee` `0x2E4C…2738D`.
- The pool's `seize` is a flag and its `sweep` pays `poolBalance` to the
  **operator** — an operator is not a trader, and neither buys nor sells a floor.
- The one transaction worded "trade" in the record is Aave's approve ("Approve
  Unlimited WETH for trade on Aave: Pool V3", `0xf466…d31a`), and the one
  "swap" is an incoming 0.0217 ETH receipt from SwftSwap (2023-09-01). Neither
  is a floor trader.
- The bridge deploys credit as ETH for a lock (`creditBridge`), and it is
  structurally disconnected: its balance 0, `totalBridgeDeployed` 0, and the
  callback `0x6EF4…9D41` has no verified source.

So if "floor trader" means a party who takes the other side of the leverage, the
record has none: the floor is an oracle, the credit line is a recorded maximum,
and the only operator moves the pool's own books.

## 4. Is any of this leverage open today?

No. The leverage is the design; the position is zero and unencumbered:

- Aave collateral 0 and debt 0 on all three EWB accounts, health factor at its
  maximum; all six `borrowAllowance` rows 0 — USDC and WETH.
- The bridge's `bridgeBalance` 0 and `totalBridgeDeployed` 0; the callback
  `0x6EF4…9D41` (no verified source) is where `creditBridge()` and
  `deltaVault()` both point.
- The vault's own USDC debt, Aave position and lock state were never read on
  `0x2E4C…` — unstated, not zero.
- The wallet holds WETH 0, aWETH 0, USDC 1.324975, and WETH allowance to the
  Aave v3 Pool 500.

## 5. What would make the leverage real

The Part A items in `IMPACT-ASSESSMENT-MINTING-RIGHTS-VS-RINGFENCE.md` — Tier 1
(unlock debt guard, 636/640 exclusion, non-zero 1.5 floor, face floor) and Tier
3 (oracle heartbeat, LTV ladder, expiry) first — then the deployed credit
route, the USDC terms, collateral on the borrowing account, a delegation from
that account, and Circle's on-chain authorisation and settlement model.

And first, the `onBehalfOf` mismatch: the deployed `borrowUSDC` draws for itself
(`onBehalfOf = address(this)`), so a delegatee drawing against a delegator needs
`Pool.borrow(USDC, amount, 2, 0, delegator)` sent by the delegatee, with the
delegator's collateral behind it — `ONBEHALFOF-AND-CREDIT-AUDIT-FIX.md` gives
the three readings to take first. Release remains blocked; this explanation
signs, approves, supplies or borrows nothing.
