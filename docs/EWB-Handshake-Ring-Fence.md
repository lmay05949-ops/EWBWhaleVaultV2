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
* `EWBCreditBridge` is undeployed. The prepared deed-attachment sequence (25
  unsigned transactions from Ballet nonce 715, `deploy/deed-attachment-unsigned-txs.json`)
  also deploys and configures it: vault, fresh tiered oracle, USDC, deed
  authority, 10,000 USDC per-lock cap and 730-day term, with `fundingAddress`
  deliberately unset until a lender is named. Prepared bridge address:
  `0xecfd39f61ae238d586e59f19471244877a6fdcbc`; vault
  `0x1ed12d13ae2d710c1621877fd7bc98ce6447670b`, authority
  `0x048A9D59886F5A24532Fd72a7ED5E1f61deF6323`, oracle
  `0xcDB004aE6B70CD45bbb646750502EF659aA79c7f`, implementation
  `0x12ef80959BcA4E9144f4cb8d526ccf3FdcbB21bB`, accounts
  `0xAf53bDb68E1eaAC0858a20D72a6Fbc24567dd508` and
  `0xbEbc6932D056630A9e344D572A20eb5ffC256Deb`. Re-read the nonce and
  bytecode before signing.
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

## Pre-drawdown verification checklist

| Verification | Status before any signing |
| --- | --- |
| ERC-6551 implementation | Not deployed. Compiled runtime verified by tests and recorded manifest hash `0d477c83…0544`; creation transaction is in the unsigned JSON |
| Deed accounts #761 and #871 | Proxies exist on Mainnet (173 bytes) but point at a codeless implementation. Binding passes on the local fork (prepare workflow) and is pending Ballet's signatures |
| Dual handshake | Both approvals pass on the local fork (prepare workflow); no live accounts yet |
| WhaleVault V1 `0x7048…7529` | Cannot tier or lock 761/871 (`tiersLocked` true). The fresh `EWBUnmintedRightsVault` is the compatible vault; V1 is left untouched |
| Oracle | Oracle V1 is stale (4.29 ETH). The prepared `EWBFloorOracleFresh` switches on tier 0 = 315 ETH and tier 1 = 22 ETH; not deployed yet |
| Collateral provider | Not identified and not funded |
| Aave collateral | 0 for Ballet, #761 and #871 |
| WETH delegation | 0 to the intended delegatee (the 10,000 USDC delegation belongs to the old deployed route) |
| Health factor after borrowing | Not live; unit/mock paths only; no drawdown authorised |
| Settlement | Ballet only in the prepared configuration and transaction sequence |
| Repayment and deed release | Fail-closed debt checks and round reconciliation are covered by green Foundry tests; not exercised with live funds |
| Mainnet fork tests | Local-fork `prepare` workflow passed at nonce 715; authenticated `fork-preflight` is still blocked on unset repository variables and the funded-fork job on the RPC secret |

Financial HOLD remains active until every line is independently verified live.

