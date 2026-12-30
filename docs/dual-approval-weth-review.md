# Dual approvals and WETH accounting

Financial HOLD remains active. No configuration or deployment is approved by this patch.

## Approval policy

Only the owner may approve the immutable implementation. Approval pins its runtime hash. A proxy implementation would need independent review of its upgrade mechanism. Revocation immediately disables draws and invalidates prior signatures. Revocation after binding is permanent for that instance. Repayment remains available. Each authority binds one deed only.

The designated recorder must point back to this authority and identify a dedicated provider with zero WETH variable debt. Choose either the bridge or the handshake per instance. Only that recorder may report a draw or repayment. The handshake uses the authority's vault and requires the same nonzero lock ID and deed hash.

For the exact EIP-712 schema see APPROVAL and deedApprovalDigest. Use a unique deed hash covering the full terms including the intended vault lock ID, expiry, parties and collateral. Verify the selected recorder and provider before any approval. Separate ERC-1271 signatures are required from both registry-derived accounts. Stored approvals are rechecked at binding and at draw. Two account approvals do not establish two distinct beneficial owners. The owner cannot substitute a Ballet signature. The old ownerOf-based implementation cannot establish control of these unminted rights. The mock signers are test fixtures only. No production signing implementation has been selected.

## Entry points reviewed

| Path | Accounting |
| --- | --- |
| Bridge drawWETH and drawETH | Shared _draw checks the gate and calls recordDraw before settlement |
| Handshake borrowAndForward, bindAcceptAndDraw and bindAndDrawAsBallet | Shared _borrowAndForward verifies the gate and calls recordDraw atomically |
| Both repayWETH functions | Pass the actual Pool repayment and pre-call debt to recordRepay |
| Direct provider repayment or interest accrual | Live balanceOf(provider) updates debtWeth and release checks. External actions do not emit local recorder events. |

A designated provider must isolate the WETH position. Any unrelated variable WETH debt on that address counts toward the outstanding balance. Aave's debt token is the balance source, including during release. Two wei of tolerance apply only to the scaled-debt delta check. The lifetime gross cap is 20 WETH. Repayment never restores capacity.

The separate USDC delegatees and historical deed-credit-handshake subtree do not service this WETH authority. Do not delegate to alternative routes. This contract cannot constrain unrelated contracts or the provider's direct Aave actions. It verifies an existing vault lock and does not prevent the underlying vault owner from unlocking elsewhere.

## Validation

Run forge build and forge test --match-contract DualApprovalTest. The fixture uses ERC-1271 validators with separate test keys, mocked registry, NFT, vault and oracle reads, and simulated Aave debt updates. It is not a mainnet fork certificate. Keep the deployment workflow, independent implementation approval, real lock, oracle and provider funding checks in force.
