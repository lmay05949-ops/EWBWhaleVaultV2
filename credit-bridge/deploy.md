# EWBCreditBridge — deploy, configure, verify, open round 1

Owner-only route: every transaction below is sent by Ballet
`0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`. Nothing here is signed or sent by
this repository. `credit-bridge/record.json` holds the address once deployed and
is what `credit-bridge/index.html` and `round/index.html` read first.

Build settings (for Etherscan/Sourcify): `0.8.19`, optimizer enabled runs 200,
`viaIR: false`, `evmVersion: "cancun"`, metadata `ipfs`, MIT. The verification
package is `credit-bridge/build/standard-json-input.json`, produced by the
`credit-bridge-build` workflow together with `creation.hex`, `runtime.hex`,
`abi.json` and `sha256.txt`.

## 1. Deploy (contract creation, no constructor arguments)

Send a creation transaction from Ballet with data = `creation.hex`
(`credit-bridge/build/creation.hex`). `owner` becomes Ballet. Record the
receipt's `contractAddress` in `credit-bridge/record.json` (`address`,
`deployedAtBlock`, `deployTransaction`) and mark the status deployed.

Verify the source:

- Etherscan → Verify & Publish → Solidity (Standard-Json-Input): paste
  `credit-bridge/build/standard-json-input.json`; contract name
  `contracts/EWBCreditBridge.sol:EWBCreditBridge`; compiler
  `v0.8.19+commit.7dd6d404`; constructor arguments empty.
- Or keyless: `forge verify-contract --verifier sourcify --chain 1 <address> EWBCreditBridge`.
- Or from the live site, the Worker's `/api/verify` route (needs `ETHERSCAN_API_KEY` set on the Worker).

## 2. Configure (owner-only setters, no USDC outstanding yet)

Each is one Ballet transaction to the bridge:

| Setter | Argument |
| --- | --- |
| `setVault(address)` | the EWBWhaleVault the lock lives in |
| `setOracle(address)` | the oracle the vault reads (must equal `vault.oracle()`) |
| `setUsdc(address)` | `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48` |
| `setFundingAddress(address)` | the USDC funding address that approves the bridge |
| `setLtvBps(uint256)` | agreed LTV in bps (≤ 10000) |
| `setMaxPerLockUsdc(uint256)` | per-lock cap in USDC base units (6 decimals) |
| `setMaxDeviationBps(uint256)` | optional; defaults to 500 (±5%) |
| `setTermSeconds(uint256)` | term in seconds; defaults to 365 days |

Every setter reverts `DebtOutstanding` while USDC is outstanding, so configure
before opening round 1.

## 3. Fund the facility

From the funding address: `USDC.approve(bridge, principalUsdc)` so the bridge
can `transferFrom(fundingAddress, borrower, principalUsdc)`.

## 4. Open round 1 (owner transaction)

`finance(uint256 lockId, address borrower, uint256 principalUsdc)` — callable by
the owner or by the configured vault (`bindAndFinance`). The bridge checks, in
order: the lock is active in the vault and not expired, tokens and face are
non-zero, `vault.oracle() == oracle`, the oracle floor and ETH/USD are fresh
and within `maxDeviationBps`, principal ≤ LTV credit and ≤ `maxPerLockUsdc`,
the funding address holds enough USDC, the transfer lands exactly, and the
lock has no open loan. It records loan 1 and round 1 (state Open) and emits
`Financed` and `RoundOpened`.

## 5. Read back from the deployed bridge

`round/index.html` reads all of these at one pinned block; the same calls by
hand:

- `roundCount()` → 1; `getRound(1)` → lockId, loanId 1, borrower, principal, openedAt, state 1 (Open)
- `getRoundValuation(1)` → faceValueETH, faceValueUSD, floorETH, ethUsd, maxCreditUsdc, facilityUsdcBefore
- `getRoundReconciliation(1)` → zeros while the round is open
- `roundProgress(1)` → `bool[8]`: (1) lock verified, (2) oracle valuation, (3) facility USDC confirmed, (4) USDC released, (5) obligation recorded, (6) repayment received, (7) reconciled, (8) next round permitted
- `verifyLock(lockId)`, `facilityUsdc()`, `nextRoundAllowed(lockId)`, `outstandingByLock(lockId)`, `canUnlock(lockId)`
- `loanSummary(1)` and `loanTerms(1)`

Record `roundId`, `loanId`, `lockId`, `borrower`, `principalUsdc`, block and
transaction hash in `credit-bridge/record.json` under `round1`.
