# Deploy full deck — four contracts, in order

Read-only pack. Nothing signed, broadcast or deployed. Every address that is not a
real Mainnet contract is filled from a deployment receipt.

## 1. Order

| # | Action | Args | Type |
| --- | --- | --- | --- |
| 1 | `EWBTokenBoundAccount()` | none | creation |
| 2 | `EWBFloorOracleFresh(0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419)` | Chainlink ETH/USD feed | creation |
| 2a | `setTierFloor(0, 315 ether)` | owner call on #2 | call |
| 2b | `setTierFloor(1, 22 ether)` | owner call on #2 | call |
| 3 | `EWBWhaleVaultLifecycle(oracle, implementation)` | #2 and #1 | creation |
| 3a | guardian setter | only if a separate guardian | call |
| 4 | `EWBCreditBridge()` | none | creation |
| 4a | bridge config: vault, oracle, USDC, funding address, 8,100 LTV, 500 deviation, per-lock USDC cap (owner-set; 200,000 is the deploy-workflow default), 365-day term | owner calls on #4 | calls |
| 4b | vault-to-bridge link | owner call on #3 | call |

Not atomic: a later failure leaves the earlier deployments in place.

## 2. Fixed addresses

Owner / signer / beneficiary `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`;
USDC `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48`; collection
`0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4`; ERC-6551 registry
`0x000000006551c19487814612e58FE06813775758`; Chainlink feed
`0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419`; verified vault
`0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529`; its oracle
`0x5a82a37899219f58cBd21D7F1873554eb5A21bEe`.

The collateral is native ETH, read at each ERC-6551 account: the vault and the
account read no wrapped token (only the legacy `EWBWhaleVaultFresh` test vault
still does).

Fork-VM only, never a Mainnet target: `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC`,
`0xFa12db4D7bB6b83e9B340FDE4a9A7281787a22D6`,
`0xF62849F9A0B5Bf2913b396098F7c7019b51A820a`,
`0x2e234DAe75C793f67A35089C9d99245E1C58470b`.

## 3. On each wallet prompt

From `0xc82A…46cf`; value 0 on every creation; nonce from a live read just
before approving; gas limit your own estimate plus a buffer; explicit tip (2 gwei,
or lower at a 0.15 Gwei base); max fee = 2 × base + tip, never a default.

Etherscan "Contract Creation" rows are the deploys (To blank); every other row
is a call. Verify each contract on Etherscan after it deploys.

## 4. Still open

- Manifest fixes sit on `ring-fence-777` only, not merged to `main`; the gas
  table and bytecode hashes need regenerating from one build commit.
- Wallet balance must be re-read live: the recorded 0.000193 ETH was short of
  the 0.000558 ETH four-contract creation cost.
- Lifecycle safeguards fixed in source on `ring-fence-777` and run in the
  Cloud Build preview (17/17 lifecycle, 6/6 fork, 75 total, block 26680172):
  a Bound right that is never borrowed unlocks after 365 days
  (`unlockMintingRights`), and the account lien can only be released while
  no secured obligation remains (Bound, Repaid or Resolved).
- Collateral is native ETH: `EWBWhaleVaultLifecycle` reads `account.balance`;
  `EWBTokenBoundAccount` holds `lienETH` on `address(this).balance`. No
  wrapped token is read by the deploy stack.
- The lock-up agreement is corrected: one V1 vault and exactly three fresh
  rights (22 / 315 / 315 native ETH, 652 ETH face), the 652 ETH backing
  target segregated per account, the 630 ETH two-lock clone record kept
  apart, 636 and 640 excluded, the three assets kept distinct. Circle terms
  still open: APR, funding address, guardian.
- Owner decisions: 315 / 22 ETH floor valuation evidence, guardian, the 730-day
  extension ceiling, the funding address; the initial lock term is 365 days
  (not 730), and a $1M facility needs a higher per-lock USDC cap than the
  200,000 default (three locks at that cap give 600,000 USDC).
- The Atomic route (`AtomicErc6551Token`, `UsdcEscrowLeg`, `SelectiveLayerPull`,
  `ForkUsdcGorilla`, `CircleMintSettlementGate`) is agreed but has no deploy
  steps in this deck yet; its source check is in `ATOMIC-ROUTE-VERIFICATION.md`
  — three slices allowed, `lockLiquidated` answered, native ETH collateral,
  escrow release not gated by the lock, no deployments yet.
- Tests passed (141/141 plus the fork suites) are not an independent audit.
