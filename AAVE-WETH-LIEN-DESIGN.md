# Aave WETH credit delegation / EWB lien design

Status: proposed, not executable or funded. Ethereum chain 1. No transaction authorization.

## Boundaries
Aave credit delegator must have eligible Aave collateral and explicitly grant variable debt delegation. EWB native ETH liens are separate security accepted by the lender, not Aave collateral. Aave liquidation rules remain independent. Existing WETH spending allowance is not debt delegation.

## Proposed terms
Rights 9332, 9246, 8949; target segregated native ETH 315, 315, 22 respectively, not verified balances. Initial term 730 days, maximum 1095 days. EWB enforcement only on verified financing default. WETH debt differs from existing USDC accounting; no automatic conversion or draw. Owner wallet 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf is not presumed to be delegator or lender.

## Implementation gates
- Resolve delegator, borrower, lender acceptance, beneficiary, amounts, APR, repayment and recovery terms.
- Verify Aave pool and reserve variable debt token from chain reads; read borrowAllowance(delegator, delegatee), collateral capacity and health factor. Never infer delegation from ERC20 allowance.
- Verify ERC-6551 account ownership, native balances, lien priority and lock expiry; prevent double pledging and double recovery.
- Design explicit WETH-denominated debt accounting and accrued interest reconciliation; existing USDC bridge must not be reused without unit and settlement review. Aave debt repayment and EWB write-off are distinct.
- Reconcile Aave liquidation and EWB default-only enforcement; no claim that EWB prevents Aave liquidation.
- Test unauthorized borrowing, insufficient delegation, price moves, maturity, partial repayment, liquidation, stale oracle, rounding, replay, and reserve withdrawal risks on a pinned fork.
- Verify production build (reported baseline a6f619f, solc 0.8.19, Paris, optimizer 200, via_ir false); regenerate hashes and simulate before any separate signing approval.

## Execution
Read-only monitoring first. No approvals, collateral locking, funding, borrowing, liquidation, deployment or broadcast authorized by this design. No contract implementation or audit is represented by this document.
