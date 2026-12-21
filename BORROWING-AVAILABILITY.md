# EWB V2 — Borrowing Availability and Important Limitation

## Theoretical capacity is not withdrawable cash

The approved collateral allocation is 652 WETH across three separate ERC-6551 accounts:

| NFT | WETH backing |
| --- | ---: |
| #4283 | 22 WETH |
| #5919 | 315 WETH |
| #6037 | 315 WETH |
| **Total** | **652 WETH** |

At the approved 81% LTV, the arithmetic borrowing ceiling is **528.12 ETH-equivalent** (652 × 0.81). This is a theoretical ceiling only. It is not money automatically available to withdraw, a lender commitment, or a guarantee that any amount can be borrowed.

## Conditions required for an actual loan

Actual borrowing requires all of the following:

1. A lender willing to provide the funds.
2. Sufficient lending liquidity.
3. A fully implemented, deployed and verified borrowing integration that supports the intended collateral and loan asset.
4. All required collateral deposits, approvals and borrowing permissions.
5. Successful on-chain transactions, followed by independent verification that the borrowed funds were received by the intended recipient.

**Deployment of the EWB V2 contracts, creation of ERC-6551 accounts or depositing WETH does not, by itself, create a loan or guarantee access to funds.**

No borrowing, withdrawal or lender commitment may be represented as completed until independently verified on-chain with transaction hashes and read-back evidence.

## Scope and safety

- The three approved EWB allocations remain separate; WETH must not be pooled or double-counted.
- NFT #640 and NFT #636 are excluded from the three-lock EWB lifecycle allocation. Any separate use of #640 as collateral requires its own explicit review and approval.
- The Aave delegated-borrow route is a separate integration and must not be treated as operational merely because the core EWB V2 contracts are deployed.
- WETH is not native ETH. Paying network gas in ETH requires a separately verified source of native ETH and any necessary unwrap transaction.
