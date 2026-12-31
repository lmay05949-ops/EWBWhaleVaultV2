# EWB 10,000 USDC drawdown — financing status (HOLD)

Status: **HOLD / NO-GO.** Nothing signed, deployed or broadcast. This page
records the state read directly from Ethereum Mainnet at block 26,721,659
(public RPC eth_call/eth_getCode/eth_getBalance), plus the verified source of
Whale V1 (Sourcify 51382923) and the wrapper source. It is not a valuation,
not legal advice and not an approval to sign.

## Update — Route One package (supersedes the blockers below)

The live process is `EWB-RouteOne-Loop-Checklist.md` and the calldata is
`EWB-RouteOne-Full-Draw-Transactions.md`. Where this page conflicts with them,
they are current:

- **Provider and collateral.** Ballet `0xc82A…46cf` supplies the WETH itself
  and is accepted as `wethProvider_`. Collateral is fixed at **20 WETH**
  (HF ≈ 2.66 at block 26,751,710 prices: WETH $1,584.77, USDC $0.99976,
  liquidation threshold 84%; HF 2.0 down to $1,190.20 ETH), not the ~15 WETH
  bare minimum.
- **Security.** Whale V1 `0x7048…07529` is not used (`tiersLocked`). Ballet
  deploys a fresh copy of its verified source, then `setTokenTiers([761,871],[0,0])`,
  then `lockMintingRights([761,871], purpose, expiry)` → lock ID 1, face 630 ETH.
  No clone; the V2 clone `0x7B9f…9A08` was rejected.
- **Contract.** The Route One wrapper is `EWBRouteOneFundingWrapper`
  (`deed-credit-handshake/contracts/`, artifact `route-one-unsigned-build`). The
  older `EWBDeedCreditHandshake` sources and the compiled package under
  `verification/` are that earlier contract, not the wrapper.
- **Oracle.** `EWBGorillaOracle.setManualFloor(315e18)` first; keep `ewbPool`
  unset. The 50 ETH `MAX_MANUAL_FLOOR_NO_TWAP` cap applies only inside the
  `ewbPool != 0` branch, so it does not bind here.
- **Section 6c.** The wrapper enforces
  `borrowAllowance(Ballet, 0x2E4C…2738D) <= 855162000`. Ballet's allowance read
  10,000,000,000 at block 26,751,608 and must be reduced before the draw.
- **Build hashes.** Recorded in `route-one-deed-rights.json` under `build`
  (creation sha256 `bc5cf7e5…fef6`).
- **State.** Nothing signed, deployed or broadcast: Ballet nonce 716 at block
  26,751,608, WETH 0, ETH 0.014300.

## 1. The three layer tokens cannot fund the drawdown

Read at block 26,721,659; each is a fixed-supply ERC-20 (10,000 tokens, 18
decimals), not a proxy, no verified Sourcify source, and held almost entirely
by Ballet `0xc82A…46cf`.

| Address | Actual identity | Ballet balance | Aave position (collateral / debt / available / HF) | aWETH | WETH | USDC | WETH allowance to Pool | borrowAllowance to Ballet |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `0x2D680db489086a45b2958CaE5BA19E4CF1d93042` | EWB Layer 2 — Utility Liquidation Layer (**L2T**) | 10,000 | 0 / 0 / 0 / max | 0 | 0 | 0 | 0 | 0 |
| `0xbe56B4f4A9B25aB07bD4F7EB9bBE77ec7f357e38` | EWB Layer 1 — NFT Liquidation Layer (**L1T**) | 10,000 | 0 / 0 / 0 / max | 0 | 0 | 0 | 0 | 0 |
| `0x779fbf05fe5Cdef3F8E8edcA320d218B17e08c3d` | EWB Layer 3 — Credit Extraction Layer (**L3T**) | 9,999.95 | 0 / 0 / 0 / max | 0 | 0 | 0 | 0 | 0 |

Native ETH of each contract: 0. Labels corrected: `0x2d68…` is the token named
Layer 2 (L2T) and `0xbe56…7e38` is the token named Layer 1 (L1T); the earlier
suffix `0xbe56…57e38` was a typo. The Position Desk also lists another L1T at
`0x5871F0C7890473004227906827F3D40e5Bb8732C`, not part of this audit.

Conclusion: these three tokens are **not** Aave-listed collateral, hold no WETH
or USDC, have no Aave position and no approvals/delegation. Remove them from the
eligible WETH supplier list; keep them in the EWB architecture as off-chain/
stated value, not as Aave funding capacity. Holding them in Ballet's wallet does
not raise the Aave health factor.

## 2. Revised financing route

EWB private deed security → external WETH provider supplies WETH to Aave V3 with
`onBehalfOf = Ballet` → 10,000 USDC borrowed variable (mode 2) by the wrapper on
Ballet's behalf → USDC to Ballet wallet in the same transaction.

Collateral required at the last price read (block 26,721,458: WETH $1,590.21,
USDC $0.999872, WETH LTV 81%, liquidation threshold 84%): **~14.97 WETH**
(≈ $23,806) for the wrapper's projected HF ≥ 2.0 gate on 10,000 USDC. Bare Aave
LTV would be ~7.76 WETH; the wrapper's hardcoded `MIN_HF = 2.0` binds.

Ballet today holds 0 WETH, ~0.0318 ETH, 1.324975 USDC and 0.163379 USDT; its
WETH allowance to the Aave Pool is 500 wei and its Aave account is empty. The
existing Nov 2026 WETH approval is not live.

## 3. Two blockers

**Funding.** No genuine WETH provider is established. Either a third-party
wallet supplies ~14.97 WETH with `onBehalfOf = Ballet` (approve Pool, supply),
or Ballet acquires/wraps the WETH itself. On-chain the aWETH belongs to Ballet's
account; the provider's protection is the deed and private terms. Interest on the
Aave USDC variable debt is Aave's floating rate; the private financing rate,
repayment and default terms are not yet agreed or recorded.

**Security.** No eligible EWB rights lock exists that the wrapper can accept:

- Whale V1 `0x7048…07529` (verified source, matchId 51382923) has
  `tiersLocked() = true`; only token 1 has a tier (tier 8); tokens 761 and 871
  are unassigned. `setTokenTiers` reverts `"Tiers permanently locked"` and
  `lockMintingRights([761, 871], …)` reverts `TierNotAssigned(761)` (`lockCount`
  is 0). The wrapper hardcodes `WHALE = 0x7048…07529`, so its `_security()` check
  cannot pass on V1 for 761/871.
- Whale V1 `lockMintingRights` also calls `EWBGorillaOracle.getFloorPriceETH()`
  without try/catch — it currently reverts "Manual floor price is stale — owner
  must update" (`manualFloorETH` 4.29 ETH set at 1796540843, `manualFloorMaxAge`
  604,800 s; `ewbPool` zero, TWAP reverts "Pool not set") — and enforces a ±5%
  deviation between the batch average tier floor (315 ETH) and the oracle floor;
  `MAX_MANUAL_FLOOR_NO_TWAP` is 50 ETH while `ewbPool` is zero.
- The V2 clone `0x7B9f…9A08` has `tiersLocked = false` and 761/871 unassigned,
  but its two existing locks (`lockCount` 2) cover tokens 636 and 640, its source
  is unverified, and the wrapper does not point at it.
- The wrapper (EWBDeedCreditHandshake, undeployed) also requires a fresh oracle
  floor ≤ 315 ETH per right on every bind/accept/draw; its compiled Etherscan
  package predates that oracle check and must be regenerated.

## 4. What is established and what is not

Established: 10,000 USDC initial drawdown, 20,000 USDC non-revolving cumulative
cap, 730-day security term, Ballet settlement, Aave native pricing/lending rules,
one Ballet drawdown transaction (`bindAndDrawAsBallet`, selector `0xc0f7bc13`)
after setup, right token IDs 761 and 871 named by the owner.

Not established: WETH funding provider; an eligible lock over 761/871; wrapper
deployment and Etherscan verification; exact-tranche `approveDelegation` to the
wrapper (`0x72E9…D004`, `10000000000`); freshness of the EWB oracle; private
interest/repayment terms; lender acceptance. No contracts were modified in this
audit.
