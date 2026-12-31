# Over-collateralised 510,000 USDC facility on the ERC-6551 deed stack

Status: unsigned, undeployed, nothing signed or broadcast. Financial HOLD active.

## Agreed rule: over-collateralise at all times

The owner approved over-collateralisation as the standing condition of the
510,000 USDC payout. On the ERC-6551 deed-validation route that means:

- Collateral is 800 WETH supplied to Aave V3 Core by the delegator (the Aave
  provider); the deed face (630 ETH) is never Aave collateral. With debt also
  in WETH, the health factor is price-independent: 800 WETH at the 84 % WETH
  liquidation threshold against 314.86 WETH borrowed is HF **2.134**, and HF
  2.0 needs 749.67 WETH, leaving a 50.33 WETH buffer.
- Every draw passes the bridge's in-contract gate: HF >= 2.0 before and after
  the borrow, collateral > 0, delegation >= amount. A draw that would take HF
  under 2.0 reverts atomically, including the Aave debt and the authority
  record.
- The facility cap is 315 WETH, half the 630 ETH combined deed face. The deed
  face therefore covers the whole debt 2:1, and no draw can pass 315 WETH
  (the authority's `recordDraw` refuses it, rolling the whole draw back).

## Route and roles

- Four-contract deed stack: `EWBUnmintedDeedAccount` (ERC-6551 accounts for
  unminted #761/#871), `EWBUnmintedRightsVault`, `EWBMintingRightsAuthority`,
  `EWBAaveDrawdownBridge`.
- Ballet `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` owns the authority, the
  bridge and the swap route, and is the sole USDC settlement beneficiary.
- A separate delegator is the bridge's immutable `provider`: it supplies the
  800 WETH, takes the WETH variable debt via `onBehalfOf` and delegates WETH
  borrowing to the bridge (exact cap 315 WETH). It must not be Ballet.
- The bridge borrows WETH, swaps on the fixed Uniswap V3 SwapRouter
  `0xE592427A0AEce92De3Edee1F18E0157C05861564` 0.05 % WETH/USDC pool with
  `amountOutMinimum` equal to the tranche, and transfers all USDC to Ballet.

## Cap raise (why the contracts changed)

The deed stack was written with a 20 WETH shared cap on both the authority and
the bridge, which covers only ~32.7k USDC at the live price. Both now carry the
cap as a Ballet-settable value frozen before the first draw:

- `EWBMintingRightsAuthority.setFacilityCap(uint256)` — default 20 WETH
  (`FACILITY_CAP_WETH`), ceiling `DEED_VALUE_ETH` (630 ETH), refused once
  `drawnWeth != 0`.
- `EWBAaveDrawdownBridge.setLifetimeCap(uint256)` — default 20 WETH
  (`LIFETIME_CAP_WETH`), ceiling the 630 ETH deed face, refused once
  `drawnWeth != 0` (`DrawAlreadyRecorded`); a cap below the current draw limit
  lowers that limit too, and `setDrawLimit` can never pass the lifetime cap.

Note on the deed ID: the off-chain deed ID is derived with
`facilityCapWeth = 20e18` (see `deploy/deed-only-unsigned-txs.json`,
`deedIdDerivation`). The authority stores that hash as given and never
recomputes it, so raising the cap on chain leaves the deed ID and the vault
lock untouched; the paper deed should still be amended to record the 315 WETH
cap, the 800 WETH collateral and the 510,000 USDC payout.

## Staged tranches

`scripts/build-usdc-deed-payload.mjs` writes `deploy/usdc-deed-unsigned-txs.json`:

| Stage | USDC minimum | WETH drawn | Cumulative limit | Projected HF after |
| ----- | ------------ | ---------- | ---------------- | ------------------ |
| 1     | 10,000       | 6.18       | 6.18             | 108.74             |
| 2     | 100,000      | 61.74      | 67.92            | 9.890              |
| 3     | 400,000      | 246.94     | 314.86           | 2.134              |

Each tranche draws 1 % more WETH than the reference price ($1,636.04) needs, so
the swap cannot undershoot the tranche minimum; any excess USDC settles to
Ballet with the rest. Sequence: 15 deed-stack steps (Ballet nonces 715-729,
from `deploy/deed-only-unsigned-txs.json`), bridge creation at nonce 730 with
`provider` (Ballet by default; rebuild with `PROVIDER=0x…` for a separate
delegator), `setRecorder(bridge)`, `setFacilityCap(315 WETH)`,
`setLifetimeCap(315 WETH)`, the provider's Aave setup (approve, supply
800 WETH, E-Mode 0, `approveDelegation(bridge, 315 WETH)` — in Ballet's nonce
chain when Ballet is the provider, otherwise signed by the delegator), then per
stage `setDrawLimit` followed by `drawUSDC(amountWad, minUsdcOut, deadline)`.
That is 29 Ballet transactions (nonces 715-743) in the default Ballet-provider
build. The wrapper answers the authority recorder gate with
`outstandingByLock`, so the deed cannot be released or unlocked until the WETH
debt is repaid. See `docs/EWB-Wrapper-Sign-Off.md` for the sign-off sheet.

Only stage 1 (the 10,000 USDC draw) is offered for immediate authorization;
stages 2 and 3 require fresh authorization after the prior stage is verified on
chain. The deadline defaults to 2027-07-01T00:00:00Z and the lock expiry to
2029-03-01; rebuild with `DEADLINE` / `EXPIRY` if signing later.

## Alternative kept ready

The direct delegated Aave Pool route needs no custom contract and no cap:
`deploy/usdc-10k-first-unsigned-txs.json`, `deploy/usdc-payout-delegated-unsigned-txs.json`
and `deploy/usdc-payout-tranches-unsigned-txs.json` hold the same 800 WETH
collateral and 10,000 / 100,000 / 400,000 USDC borrows on the delegator's
behalf with Ballet signing only the borrows.

## Build checks

`test/FacilityCap.t.sol` covers the default caps, owner-only setters, the
630 ETH ceiling, draws above 20 WETH enabled only when both contracts' caps are
raised, atomic rollback when the authority still refuses, and the freeze after
the first recorded draw.
