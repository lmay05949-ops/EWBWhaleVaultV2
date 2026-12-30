# Handshake ring-fence and Route One vs repeat lending

Financial HOLD is active. Nothing is signed, deployed or broadcast. These
handshakes are **not certified for live financing**; none of them moves real
funds in any certified path yet.

## The components, fenced apart

Each component is a distinct contract version with its own scope. They are not
interchangeable and one does not replace another.

| Component | Source | Financing logic | Revolving? | Ring-fence |
| --- | --- | --- | --- | --- |
| Route One funding wrapper | `deed-credit-handshake/contracts/EWBRouteOneFundingWrapper.sol` | 10,000 USDC single draw (20 WETH collateral supplied to Aave on behalf of Ballet) | No — single shot | Initial 10,000 USDC drawdown only; `bindAndDrawAsBallet` consumes the tranche |
| Packaged USDC deed credit handshake | `deed-credit-handshake/contracts/EWBDeedCreditHandshake.sol` | 20,000 USDC cumulative facility, 10,000 initial | No — non-revolving | Older USDC handshake; a different contract version from the WETH handshake below |
| Current WETH deed credit handshake | `contracts/EWBDeedCreditHandshake.sol` | 20 WETH facility | No — non-revolving | WETH handshake; not the same version as the packaged USDC handshake |
| Two-right deed binding | `deed-credit-handshake/contracts/EWBTwoRightDeedBinding.sol` | None — deed and lock verification only | — | Verification only; holds no facility and originates no draw |
| Credit bridge round loop | `contracts/EWBCreditBridge.sol` | USDC from a configured `fundingAddress` under LTV, per-lock cap and term | Yes — repeat rounds, one lock at a time, after full repayment and reconciliation | The only repeatable lending loop; requires independently funded liquidity and debt reconciliation before the next round |

Rules:

1. Route One is the proposed route for the **initial 10,000 USDC drawdown** only.
2. For lending after repayment, use the **EWBCreditBridge round loop**. Do not
   model Route One or either handshake as a repeatable loop.
3. The packaged USDC handshake and the current WETH handshake are different
   contract versions. Do not mix their ABIs, parameters or digests.
4. `EWBTwoRightDeedBinding` verifies deeds and locks; it does not lend.
5. The missing component for lending is **funded liquidity and verified live
   deed enforcement**, not another lending loop.

## Live status (read-only, unchanged by this document)

* ERC-6551 accounts #761 and #871 exist as proxies pointing at an
  implementation address with **no bytecode**; the hardened
  `EWBUnmintedDeedAccount` is not deployed (predicted by the prepared unsigned
  transactions from nonce 715).
* No lock over #761/#871 exists on a live compatible vault; the prepared
  unsigned transactions deploy `EWBUnmintedRightsVault` and
  `EWBMintingRightsAuthority` and bind the deed (single-shot, HOLD).
* `EWBCreditBridge` is undeployed. The prepared deed-attachment sequence now
  also deploys and configures it (vault, fresh tiered oracle, USDC, deed
  authority, 10,000 USDC per-lock cap, 730-day term) with `fundingAddress`
  deliberately unset until a lender is named.
* No funded collateral provider is confirmed. Ballet holds 0 WETH and 0 USDC
  allowance to the new bridge; the Escrow holds 0 USDC and cannot `approve`.
* The older Aave USDC delegation (10,000 USDC) is a borrowing permission on
  the old deployed route, not cash and not a commitment to the new bridge.

## Deep audit findings fixed on this branch

* `EWBUnmintedRightsVault` lacked `calculateFaceValue(uint256[])`, which
  `EWBCreditBridge` calls on the tiered valuation path; the bridge could not
  value a live lock over #761/#871. Added, with the same fixed 315 ETH
  per-right face and oracle ETH/USD conversion.
* The fresh oracle `EWBFloorOracleFresh` names its owner constant `OWNER`; the
  read-only Worker and the fork verifier queried `owner()` and got a bare
  revert. Both now read `OWNER()`.
* Contracts with constructor immutables (`EWBUnmintedRightsVault.oracle`,
  `EWBMintingRightsAuthority` owner/implementation/vault) never match the
  compiled template runtime hash on chain. Runtime verification now masks the
  recorded immutable byte ranges and compares against the template hash; the
  Worker does the same.
* Worker calldata for `boundAccountApproved` duplicated the `0x` prefix, which
  made the independent approval read unavailable; fixed.
