# EWBMasterWrapper — execution audit: deploy and USDC drawdown

Status: **nothing deployed, nothing signed.** Source audited at commit `d159da1`
(`contracts/EWBMasterWrapper.sol`), build artifacts published by
`master-wrapper-build`.

## 1. The outside audit's claims, checked

| Claim | Finding | Evidence |
| --- | --- | --- |
| Ballet's Aave V3 account: $0 collateral, $0 debt, $0 capacity | **Confirmed.** | Their direct `getUserAccountData(Ballet)` read via Alchemy. Corroborated here without an RPC key: Blockscout's token-balance list for Ballet shows no aWETH (`0x4d5F…14E8`), no aUSDC (`0x98C2…6F5C`), no USDC/WETH variable debt token, and 0 WETH; 1.324975 USDC, ~0.0143 ETH. At the time of writing Blockscout's JSON-RPC endpoint was rate-limited ("Too many requests"), so `eth_call` could not be re-run from here. |
| Wrapper deployment package exists | **Confirmed.** | `master-wrapper/DEPLOY-PARAMETERS.md`, `master-wrapper/build/`, `master-wrapper-build.yml`. |
| 9 of 10 constructor addresses identified, creditor missing | **Confirmed.** `creditor_` is the only empty slot; the constructor reverts `Configuration()` if it is zero. Ballet is now accepted as `creditor_` (self-administered deed), so one wallet can run the whole flow. The Aave Pool cannot fill it — it has no way to call `acceptDeed`. | `EWBMasterWrapper.sol:118`. |
| Mainnet deployment unconfirmed | **Confirmed.** No address exists. `0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738` is the **Route One** wrapper (`EWBRouteOneFundingWrapper`), a different contract. | deploy sheet. |
| Funded Aave position: zero | **Confirmed.** Same row as the first. | — |
| "Existing source defects remain a principal blocker" | **Not supported by this review** of the drawdown path (§3). Two enforcement gaps exist, neither blocks a draw (§5). | — |

## 2. The deed checks the wrapper makes — all pass on chain today

`_security()` (`EWBMasterWrapper.sol:280-288`) requires, on every `acceptDeed`,
`borrowUsdc` and `borrowWeth`:

- lock 2 in `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08` is active with token IDs
  [636, 640] and face 630 ETH — **pass** (read earlier: `active = true`, face
  `630e18`, purpose `EWB-V2-Epic-Collateral`).
- `ownerOf(636) == Ballet` — **pass**: the ERC-6551 account `0xF5e0…6a0e` reports
  `owner() == Ballet`, and that account's `owner()` is the NFT owner.
- `ownerOf(640) == Ballet` — **pass**: Blockscout token instance read
  (`/tokens/0x0c06…e3A4/instances/640` → owner `0xc82A…46cf`).
- deed account `token() == (1, 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4, 636)` and
  `owner() == Ballet` — **pass**: `0xF5e0704FA954BD2c99f85D42dD7a5c3d37856a0e`,
  ERC-6551 account created by the registry tx
  `0x81a28da8e2cd468c4df3fc65831462533b088db3afe4229f7ee7b0002a88090c`.

Note: because the check requires Ballet to own 636/640, the deed cannot be
transferred into escrow without freezing the facility — the NFT has to stay with
Ballet for `_security()` to pass.

## 3. What the wrapper assumes about Aave V3 — checked against Aave source

| Wrapper assumption | Aave V3 (aave-v3-core) | Result |
| --- | --- | --- |
| Delegated borrow needs `borrowAllowance(Ballet, wrapper) >= amount` and spends exactly that | `VariableDebtToken.mint` calls `_decreaseBorrowAllowance(onBehalfOf, user, amount)` when `user != onBehalfOf` | **holds**: the `DelegationMissing` pre-check (line 249) and the post-borrow assertion `allowance_after <= allowance - amount` (line 264) are both correct |
| `Pool.borrow(asset, amount, 2, 0, BALLET)` puts the debt on Ballet and sends the asset to the caller | `BorrowLogic.executeBorrow`: debt minted to `onBehalfOf`, `transferUnderlyingTo(params.user = msg.sender)` | **holds** |
| Aave itself enforces collateral and LTV | `ValidationLogic.validateBorrow`: collateral ≠ 0, HF > 1, `collateralNeeded <= userCollateral` | **holds**; the wrapper's HF ≥ 2.0 gate is strictly stronger and matches `EWBDeedCreditHandshake` |
| Reserve flags: bit 56 active, 57 frozen, 58 borrowing, 60 paused | `ReserveConfiguration` layout | **holds** |
| USDC 6-dec → 8-dec base: `amount * 100`; ETH/USD 18-dec: `amount * price / 1e28` | USDC 6 decimals, Aave base 8; `EWBFloorOracleFresh.getETHUSDPrice()` is 18-dec (Chainlink scaled) and the live oracle is that source | **holds** |
| `getConfiguration` returns a struct | `DataTypes.ReserveConfigurationMap { uint256 data }` — one word | **holds** |

Conclusion: **no defect in the drawdown path.** If collateral and delegation
exist, `borrowUsdc` executes.

## 4. What a drawdown needs today — four missing links, in order

| # | Step | Who signs | Call | State today |
| --- | --- | --- | --- | --- |
| 1 | Name the creditor | owner decision | — | **open** — for a self-administered deed set it to Ballet; otherwise name the lender's address |
| 2 | Deploy `EWBMasterWrapper` | Ballet | 10 args from `DEPLOY-PARAMETERS.md`; artifact evmVersion `paris` | not sent |
| 3 | Accept the deed | creditor | `acceptDeed(0x36313309a16912a3c87783e3fa178114e30e3ced6e7e3913385e376f05fb3252, rightsRoot)` selector `0x3fb54fe3` | needs `rightsRoot` — pending the 10 excluded IDs over the 9,309 rights |
| 4 | Supply collateral **to Ballet's own Aave account** | Ballet (or anyone, on Ballet's behalf) | `Pool.supply(WETH, amount, Ballet, 0)` selector `0x617ba037` | Ballet holds **0 WETH** and ~0.0143 ETH |
| 5 | Delegation to the **deployed wrapper** | Ballet | `approveDelegation(wrapper, amount)` on the USDC variable debt token `0x72E95b8931767C79bA4EeE721354d6E99a61D004`, selector `0xc04a8a10` | the existing 10,000 USDC delegation points at the Route One wrapper `0x2E4C…2738`; a new wrapper address starts at 0 |
| 6 | Make the oracle floor usable | owner | `setManualFloor(x)` on `0x5a82a37899219f58cBd21D7F1873554eb5A21bEe`, selector `0x3f38a36d` | floor is stale and `ewbPool` is a non-answering contract, so the call is capped at 50 ETH (`maxManualFloorNoTwap`); any fresh value ≤ 50 ETH passes the wrapper's gate |
| 7 | Draw | Ballet | `borrowUsdc(amount)` selector `0x631a20ba` | reverts today: no deed accepted, no collateral, no delegation to a wrapper, stale floor |

Collateral sizing: the wrapper requires `collateral × liquidationThreshold ≥
2.0 × (debt + draw)` and `availableBorrowsBase ≥ draw`. For example, at a
liquidation threshold of 83% a $10,000 USDC draw needs ≥ $24,096 of collateral
(≈ 14.9 WETH at $1,614/ETH) — read the real threshold from
`getUserAccountData(Ballet)` and confirm with `readiness()` after supplying.

Non-negotiable caveat: the collateral is supplied **to Ballet's Aave account**,
so the aTokens belong to Ballet and Ballet can withdraw them at any time. The
wrapper cannot lock them. The deed (enforced by the flags in the wrapper) is the
only thing that stays put.

## 5. Enforcement gaps found and fixed in this build

1. **Borrow after default or release.** `borrowUsdc`/`borrowWeth` now revert
   once the creditor has called `markDefault()` or the deed has been released;
   `markDefault` itself requires the deed to have been accepted and not
   released.
2. **Principal-only accounting.** `owedUsdc`/`owedWeth` are still the wrapper's
   principal record, but repayment now caps at Ballet's live variable debt,
   accepts `type(uint256).max` to settle principal plus interest, credits only
   what Aave actually took, and refunds any excess to Ballet. `releaseAllowed()`
   additionally requires Ballet's live USDC and WETH variable debt to be zero,
   so accrued interest blocks release until it is repaid. `liveDebt()` exposes
   both debt balances.
3. **Release after default.** `releaseDeed()` is callable by Ballet only when
   not defaulted; the creditor may release after a default (no liquidation).
4. **Liquidation is a flag.** `liquidateDeed()` records the event; no function
   moves the ERC-6551 account or the NFT. Enforcement is legal, not on-chain.
   Because `_security()` requires Ballet to own 636/640, moving the NFT into
   escrow would freeze the facility.

## 6. Selectors (keccak-256, checked against the empty-string and
`transfer(address,uint256)` vectors)

| Function | Selector |
| --- | --- |
| `acceptDeed(bytes32,bytes32)` | `0x3fb54fe3` |
| `borrowUsdc(uint256)` | `0x631a20ba` |
| `borrowWeth(uint256)` | `0x41fd7478` |
| `repay(uint256)` | `0x371fd8e6` |
| `markDefault()` | `0x8cff3e4b` |
| `liquidateDeed()` | `0xb8492cb1` |
| `releaseDeed()` | `0x4593eaf3` |
| `readiness()` | `0xc4c355ec` |
| `verifyRight(uint256,bytes32[])` | `0x58e63509` |
| `deedAccepted()` | `0xdacb154d` |
| `rightsRoot()` | `0xdce1a5c1` |
| `liveDebt()` | `0x48cc837c` |
| `releaseAllowed()` | `0x8c019761` |
| `outstanding()` | `0xe50d33e3` |
| `approveDelegation(address,uint256)` | `0xc04a8a10` |
| `supply(address,uint256,address,uint16)` | `0x617ba037` |
| `borrow(address,uint256,uint256,uint16,address)` | `0xa415bcad` |
| `setManualFloor(uint256)` | `0x3f38a36d` |
| `getConfiguration(address)` | `0xc44b11f7` |
| `getUserAccountData(address)` | `0xbf92857c` |
