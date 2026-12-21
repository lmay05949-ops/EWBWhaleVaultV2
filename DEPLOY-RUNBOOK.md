# Deploy runbook — the four fresh contracts and the atomic bind-and-finance step

Status: **HOLD**. Nothing has been deployed, reserved, bound, locked or
financed. This runbook records the order and the read-backs; the tested
checkpoint is `729868c` (Forge 141/141, preflight and broadcast-context
passed). The controlling values are in `DEV-PIN.md`; the constructor arguments
and creation-bytecode hashes are in `DEPLOYMENT-MANIFEST.md`.

**The script is not atomic.** Each deployment and each configuration call is
its own transaction. Stop at the first failure, record every hash and address,
and read back before continuing.

## 0. Owner inputs that must be approved before the first transaction

| Input | Status | Value to record here |
| --- | --- | --- |
| Per-lock USDC cap (`EWB_MAX_PER_LOCK_USDC`, required, no default) | **APPROVED — 200,000 USDC per lock** (`200000000000`, 6 decimals). Supply this value; the CI dry run's 100,000 USDC was only an input | 200,000 USDC per lock |
| Funding address (`EWB_FUNDING_ADDRESS`, USDC holder approved to the bridge) | **OPEN** — read its USDC balance and allowance before `finance` | |
| Extension ceiling (365 days kept, or 730 days allowed) | **OPEN** | |
| Guardian (administrator stays guardian, or a separate one) | **OPEN** | |
| Excess recovery above the outstanding claim (`excessUsdc`) | **OPEN** | |

## 1. Deploy (owner = administrator `0xc82A…46cf`, chain 1, Foundry 1.11.0)

Order: `EWBTokenBoundAccount` → `EWBFloorOracleFresh(feed)` →
`EWBWhaleVaultLifecycle(oracle, accountImplementation)` →
`EWBCreditBridge()`. Run `forge script script/DeployFresh.s.sol:DeployFresh`
with `EWB_SIMULATE_FUND=true` and `--sender 0xc82A…46cf` for the dry run;
`--broadcast` with the owner's key only after approval, and never with
`EWB_SIMULATE_FUND` (refused in a broadcast run).

| # | Step | Tx hash | Block | Read-back |
| --- | --- | --- | --- | --- |
| 1 | create `EWBTokenBoundAccount` | | | code at address > 0 |
| 2 | create `EWBFloorOracleFresh` | | | `ethUsdFeed()` = feed; `getETHUSDPrice()` live |
| 3 | create `EWBWhaleVaultLifecycle` | | | `owner()`, `oracle()`, `accountImplementation()`, `tiersLocked() == false`, `lockCount() == 0` |
| 4 | create `EWBCreditBridge` | | | `owner()`, `vault()`, `oracle()`, `usdc()`, `usdcDecimals() == 6` |

## 2. Configure (owner-only, in the script's order)

| # | Step | Tx hash | Read-back |
| --- | --- | --- | --- |
| 5 | `oracle.setTierFloor(0, 315 ether)`, `setTierFloor(1, 22 ether)` | | `getTierFloorETH(0)` = 315 ETH, `(1)` = 22 ETH |
| 6 | `vault.setGuardian(guardian)` (if a separate guardian) | | `guardian()` |
| 7 | `bridge.setVault(vault)`, `setOracle(oracle)`, `setUsdc(USDC)` | | `vault()`, `oracle()`, `usdc()`, `usdcDecimals()` |
| 8 | `bridge.setFundingAddress(funding)` (if named) | | `fundingAddress()` |
| 9 | `bridge.setLtvBps(8100)`, `setMaxDeviationBps(500)`, `setMaxPerLockUsdc(cap)`, `setTermSeconds(31536000)` | | each getter equals the approved value; `termSeconds()` = `vault.LOCK_TERM()` = 31536000 |
| 10 | `vault.setCreditBridge(bridge)` (once; the vault checks `bridge.whaleVault() == vault`) | | `vault.creditBridge() == bridge`, `bridge.whaleVault() == vault` |

Verify the deployed source on Etherscan with the exact settings in
`foundry.toml` (solc 0.8.19, optimizer 200, `evm_version = cancun`) before any
reservation.

## 3. The atomic bind and finance (one transaction)

With the tier assigned to the fresh token ID (`setTokenTiers`), its ERC-6551
account deployed through the canonical registry and holding its own WETH for the
face, and the account lien set by the holder:

`vault.bindAndFinance(lockId, tokenId, borrower, principalUsdc)` — owner-only,
not paused. It runs the same bind as `bindRight` and calls the bridge's
`finance` (callable by the bridge owner or by the configured vault only), so
the bind and the loan succeed or revert together, and the loan is reported at
`boundAt` (`dueAt == expiresAt`). The bridge's own checks (oracle floor ±5%,
LTV 81%, per-lock cap, funding balance and allowance) still apply.

| Check | Expected after the transaction |
| --- | --- |
| `vault.stateOf(lockId)` | `Financed` (a revert leaves it `Reserved`) |
| `vault.claimOf(lockId)` | principal recorded, `dueAt == boundAt + 365 days` |
| `vault.getLock(lockId)` | `tokenIds` has the bound ID, `active`, `expiresAt == dueAt` |
| `bridge.outstandingDebt(lockId)` | the principal in USDC base units |
| USDC balance of the borrower | increased by the principal |

Do not finance the same lock twice (`LockAlreadyFinanced`); do not unlock
while debt stands (`DebtOutstanding`). 636 and 640 stay excluded.

## 4. What this runbook does not claim

No deployment, reservation, binding, locking or financing is implied by the
tested checkpoint `729868c`; the tables above are to be filled from the actual
transaction hashes and read-backs.
