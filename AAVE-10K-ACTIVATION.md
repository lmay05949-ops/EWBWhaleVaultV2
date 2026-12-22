# Aave V3 10,000 USDC activation — HOLD

Owner/beneficiary: `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`.
Principal: 10,000 USDC (10,000,000,000 base units), Mainnet, variable rate.
No swaps, no wallet keys, no transactions, no use of #636 or #640.

## Existing system

The old bridge ABI exposes `fund`, `onLock`, `onUnlock`, `bridgeBalance` and a deployment ceiling; it does not expose an Aave USDC debt delegation call. The supplied Delta Vault creation code shows Lido/wstETH supply and withdrawal paths, not a demonstrated funded delegated USDC borrowing route. The old bridge callback mismatch and the old Delta Vault's inability to grant the required delegation cannot be fixed by generating calldata for an absent function.

The existing tested V3 delegatee and the debt-linked-account checkpoint `846587d34838b8d325772a16d2d86a1914565251` are the basis of the proposed separate integration. The latter is not on main; its tests involve #636 and artificially funded fork balances. Do not use these test addresses or token IDs on Mainnet. The V4 adapter in EWB-Lock-Adapter is not a substitute for the V3 implementation.

## Read-only activation gate

Run from a machine with Foundry cast and Python 3:

```sh
MAINNET_RPC_URL=<your-mainnet-rpc> EWB_DELEGATEE=<verified-deployed-delegatee> EWB_DEBT_LOCK=<verified-deployed-debt-lock> EWB_TOKEN_ID=6234 python3 scripts/aave-10k-activation-preflight.py
```

#6234 is a candidate only; its present ownership, prior liens, ERC-6551 binding and approval for use must be confirmed. The script allows previously recorded candidate IDs but does not allocate or pledge any. It fails closed if inputs, code or reads are missing; requires the actual token-bound account to be the funded delegator; checks owner, recipient, token binding, lock expiry, Aave zero existing debt, available borrow capacity, USDC delegation, reserve flags, borrow cap and projected HF. An independently funded external delegator would need a distinct acceptance agreement and a lock policy tied to that delegator's actual Aave debt rather than the account's own debt; this script does not claim to validate that alternative.

Passing these read gates does not prove lien enforceability, verified runtime authenticity, absence of other encumbrances, exact reserve liquidity or successful transaction execution. No calldata is emitted. No transaction is submitted. Fresh verification and fork simulation on the exact deployed addresses remain mandatory.

## Remaining implementation before signature

1. Confirm the deed/control agreement, current holder, absence of conflicting pledges, and a real lender/collateral provider. The prior supplied audit reports zero collateral; an oracle/face value and WETH spending approval cannot remedy that. Keep existing bridge and Delta vault untouched.
2. Review and reconcile the debt-linked implementation on a feature branch; enforce excluded IDs, full collateral protection, verifiable lock/account linkage, and no release until actual native Aave debt (including interest) is settled. Confirm authority to pledge the underlying NFT and its deed. Do not double count an Aave-supplied asset and a freely withdrawable WETH balance.
3. Add one owner-only atomic borrow-and-forward operation with fixed owner wallet, balance-delta verification, 10,000 USDC cap, post-borrow HF >= 1.5, and rollback on failed forwarding. Reconcile repayment and liquidation with the correct debt-owning account; add adversarial fork tests using permitted IDs. Existing main branch borrow/forward are separate. Do not claim this step has been implemented by the read gate.
4. Verify deployment receipts, bytecode, configuration, real collateral and delegation; run the preflight. Obtain explicit independent review and simulate the exact transaction with no artificially funded live account. Only then prepare a wallet signature for drawdown; initial deployment/approvals may require additional signatures.

Official reference: https://aave.com/docs/aave-v3/guides/credit-delegation

Status: HOLD. This PR sets up verification only; no live financing, deploy, approval, transfer or loan.
