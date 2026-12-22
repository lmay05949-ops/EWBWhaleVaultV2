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

## Prototype added (not deployed)

`contracts/EWBAaveAtomicDelegatee.sol` includes the historical debt-linked account/lock with candidate-ID and owner checks, plus a separate immutable account-bound delegatee. `borrowAndForward()` has no amount or recipient input: it attempts one lifetime 10,000 USDC draw, checks the active lock and actual Aave debt/collateral/allowance, checks post-borrow HF >= 1.5 and exact balance deltas, and atomically reverts on failure. Release checks both USDC debt and aggregate Aave debt after 365 days. Repayment is made separately through the official Aave Pool on behalf of the account; this draft offers no new repayment UI. Existing contracts are unchanged.

`test/EWBAaveAtomicDelegateeFork.t.sol` exercises exact wallet payout, outstanding-debt release refusal, repeat draw refusal, missing collateral/delegation/lock, and exclusion of #636/#640. The positive test uses synthetic 50 ETH solely in the local fork; not a live collateral finding. Tests return early with an event if FORK_RPC_URL is unset; a run without RPC is not evidence. CI supplies a fork endpoint. #6234 is a test candidate only, not an allocation.

Important limit: the account lock does not escrow or prevent transfer of the underlying NFT or settle legal title, off-chain liquidation rights, other encumbrances or pre-existing external approvals. Aave liquidates only eligible supplied assets. Treat this as a funded-account technical prototype, not a deed-backed loan approval. Review actual allowance history, NFT custody and legal enforceability independently before use.

## Remaining implementation before signature

1. Confirm the deed/control agreement, current holder, absence of conflicting pledges, and a real lender/collateral provider. The prior supplied audit reports zero collateral; an oracle/face value and WETH spending approval cannot remedy that. Keep existing bridge and Delta vault untouched.
2. Review and reconcile the debt-linked implementation on a feature branch; enforce excluded IDs, full collateral protection, verifiable lock/account linkage, and no release until actual native Aave debt (including interest) is settled. Confirm authority to pledge the underlying NFT and its deed. Do not double count an Aave-supplied asset and a freely withdrawable WETH balance.
3. Compile, run the new fork tests, independently audit the bounded atomic operation and lock, and reconcile real repayment and liquidation with the debt-owning account. Verify exact wallet and runtime before preparing any signature.
4. Verify deployment receipts, bytecode, configuration, real collateral and delegation; run the preflight. Obtain explicit independent review and simulate the exact transaction with no artificially funded live account. Only then prepare a wallet signature for drawdown; initial deployment/approvals may require additional signatures.

Official reference: https://aave.com/docs/aave-v3/guides/credit-delegation

Status: HOLD. This draft PR adds a source prototype and verification gates; no live financing, deploy, approval, transfer or loan.
