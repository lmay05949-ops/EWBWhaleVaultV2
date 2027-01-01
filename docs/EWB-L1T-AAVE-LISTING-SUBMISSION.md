# Aave V3 Ethereum — L1T asset onboarding submission (proposal)

Status: **PREPARATION ONLY.** No Aave reserve exists for L1T and no configuration
function has been called. Reserve activation is an Aave governance action.

## 1. Asset facts, read on chain (block 26,756,299)

| Field | Value |
| --- | --- |
| Address | `0x5871F0C7890473004227906827F3D40e5Bb8732C` |
| Name / symbol | `EWB Layer 1 — NFT Liquidation Layer` / `L1T` |
| Decimals | 18 |
| Total supply | `10000e18` (fixed 10,000) |
| `owner()` | `0x3f32024e79c7896AE86d49073A1ae1DB8cf64912` — **not Ballet** |
| Code size | 7,437 bytes |

Open flags to disclose in the submission: no verified source on Sourcify/Etherscan,
owner is a separate address (not the Ballet wallet), fixed supply concentrated in
few holders, and no market price exists.

## 2. Requested configuration

Collateral-only: **borrowable = false**, stable borrowing off, no eMode, no
isolation, flashloan enabled if desired, USDC as the intended borrow asset on
the borrowing side. No trading facility is requested.

Suggested parameters for risk providers to review (not asserted as final):

| Parameter | Proposal |
| --- | --- |
| LTV | 0–30% (no market price; conservative) |
| Liquidation threshold | 30–40% (must exceed LTV) |
| Liquidation bonus | 10% |
| Supply cap | 2,000 L1T (20% of supply) |
| Borrow cap | 0 (borrowable false) |
| Reserve factor | 20% |
| Interest rate strategy | default for a non-borrowable reserve |
| Oracle | EWB price source (`EWBGorillaOracle 0x5a82…1bEe` adapter) to be approved by Aave; Aave's `AaveOracle` needs a L1T source set by governance |

## 3. Risk disclosures the submission must carry

- The EWB floor oracle reads manually set values (4.29 ETH observed, stale) and
  a chainlink ETH/USD feed; a manual floor is not an independent market price.
- The declared 630 ETH / 200 million deed valuations are stated values, not
  certified realisable collateral.
- The token owner can act on the token contract outside Ballet; verify the
  ownership and any mint/burn/pause functions before listing.

## 4. Governance path

1. ARFC on the Aave governance forum (asset listing request, with the facts and
   parameters above).
2. Risk provider review (Chaos Labs, LlamaRisk) and Snapshot vote.
3. AIP and the payload executed by the Aave governance executor through the
   PoolConfigurator, which runs, in order:

| Step | PoolConfigurator function | Outcome |
| --- | --- | --- |
| 1 | `initReserves(InitReserveInput[])` | Registers the L1T reserve (aToken, variable debt token, interest strategy, treasury, incentives) |
| 2 | `setAssetSources(address[] assets, address[] sources)` on AaveOracle (oracle owner is governance) | Connects the approved L1T price source |
| 3 | `configureReserveAsCollateral(asset, ltv, liquidationThreshold, liquidationBonus)` | Collateral parameters; reverts if ltv > LT or LT > 100% |
| 4 | `setSupplyCap(asset, cap)` / `setBorrowCap(asset, cap)` | Deposit limit, borrow cap 0 |
| 5 | `setReserveBorrowing(asset, false)` (and `setReserveStableRateBorrowing` off) | Borrowable off — collateral only |
| 6 | `setReserveActive(asset, true)` | Activates the reserve |

Only the Pool address (governance executor) can call these; the EWB owner cannot.
The PoolConfigurator address must be read from Aave's Ethereum deployment before
the AIP is written.

## 5. What the EWB side must deliver with the submission

- Token contract source and ABI, plus an audit note for the 7,437-byte runtime.
- Proof of the EWB oracle adapter that will serve the L1T price.
- Distribution and lock-up statement for the 10,000 L1T.
- Confirmation that the owner `0x3f32…4912` will not pause or alter balances.
