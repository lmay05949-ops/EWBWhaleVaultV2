# HardScan public RPC diagnostic only

`HardScan public RPC diagnostic only (not a release gate)` is a separate,
manual, read-only workflow. It uses the public Ethereum RPC endpoint and
produces an explicitly labelled diagnostic artifact. Its results are
unauthenticated and cannot satisfy any HardScan release gate or establish
Circle authorization, lender approval, funding, collateral eligibility, or
drawable credit. Financial HOLD remains in force.

The workflow must exist on the repository's default branch before GitHub will
offer manual dispatch, and on the selected ref to execute. The preserved
revision `e15c179` predates this workflow, so dispatch a reviewed ref
containing it; do not move or rewrite the authenticated audit revision.
It does not use or change the `ewb-master-gate` environment or its secrets.
The existing authenticated HardScan workflow remains required.

Optional repository variables identify deployed contracts or accounts; they
are not evidence that the addresses are correct:

| Variable | Purpose |
| --- | --- |
| `EWB_DELEGATOR` | Aave account whose position and USDC variable debt are read |
| `EWB_DRAW_DOWN_ADAPTER` | Delegatee for the Aave USDC debt allowance |
| `EWB_CIRCLE_SETTLEMENT_GATE` | Deployed `CircleMintSettlementGate` |
| `EWB_CREDIT_BRIDGE` | Deployed `EWBCreditBridge` |
| `EWB_REVOLVING_FACILITY` | Deployed compatible revolving facility |

Missing addresses, unavailable historical state, and failed reads are reported
as incomplete, not zero. All facility/accounting figures are separate raw
observations: overlapping balances must not be added, and unauthenticated
public RPC results cannot verify authorized available funding. The public
provider sees queried addresses. Current anchor and financing reads share one
block and hash, rechecked at the end; historical block 26685509 is a separate
anchor comparison. The Aave variable debt token is resolved from the pool's
snapshot reserve configuration and checked against the USDC underlying asset;
failed verification skips debt and delegation reads. Review implementations
and custom proxy paths independently.
