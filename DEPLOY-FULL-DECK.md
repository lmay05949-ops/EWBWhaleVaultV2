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
| 4a | bridge config: vault, oracle, USDC, funding address, 8,100 LTV, 500 deviation, per-lock USDC cap (owner-set; at least 483,128.84 USDC for the $1M allocation — the 200,000 default is insufficient), 730-day term | owner calls on #4 | calls |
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
  Cloud Build preview (19/19 lifecycle, 6/6 fork, 77 total, block 26680377):
  a Bound right that is never borrowed unlocks after the term
  (`unlockMintingRights`); the account lien can only be released while no
  secured obligation remains (Bound, Repaid or Resolved); default is recorded
  only by the wired bridge (`recordDefault` is `onlyBridge`); a claim of the
  lien pays only `OWNER`, up to the recorded lien and up to the outstanding
  claim at the oracle price, with the surplus left in the account.
- Collateral is native ETH: `EWBWhaleVaultLifecycle` reads `account.balance`;
  `EWBTokenBoundAccount` holds `lienETH` on `address(this).balance`. No
  wrapped token is read by the deploy stack.
- Term: `LOCK_TERM = 730 days`, `MAX_LOCK_TERM = 1,095 days`; the bridge term
  is 730 days and `finance` caps the maturity at the lock's expiry, so a draw
  after binding never outlives the collateral.
- The lock-up agreement is corrected (Option A, default-only enforcement): one
  V1 vault and exactly three fresh rights (22 / 315 / 315 native ETH, 652 ETH
  face), the 652 ETH backing target segregated per account, the 630 ETH
  two-lock clone record kept apart, 636 and 640 excluded, the assets kept
  distinct. $1,000,000 USDC allocation at 81 % LTV and about $1,893.51/ETH:
  9332 $483,128.83, 9246 $483,128.83, 8949 $33,742.34. Circle terms still
  open: APR, funding address, guardian, Circle's acceptance.
- Owner decisions: 315 / 22 ETH floor valuation evidence, guardian, the
  extension ceiling, the funding address, agreed recovery costs.
- The Atomic route (`AtomicErc6551Token`, `UsdcEscrowLeg`, `SelectiveLayerPull`,
  `ForkUsdcGorilla`, `CircleMintSettlementGate`) is agreed but has no deploy
  steps in this deck yet; its source check is in `ATOMIC-ROUTE-VERIFICATION.md`
  — three slices allowed, `lockLiquidated` answered, native ETH collateral,
  escrow release reserve-protected (owner-only `setBackingToken` link once;
  `release` cannot drop below `reserveUsdc()`, the Atomic supply), no
  deployments yet. Its constructors
  enforce two prerequisites a deployment-only scope excludes: the escrow must
  hold non-zero USDC before `AtomicErc6551Token` / `ForkUsdcGorilla`
  (`ZeroSupply` / `ZeroAmount` at zero; the Atomic supply is fixed from that
  read), and a confirmed vault lock must exist before `ForkUsdcGorilla`
  (`LockNotConfirmed`); every deployer must be `OWNER`.
- Compiler: solc 0.8.19, optimizer 200, `evm_version = "paris"`, `via_ir =
  false` (solc 0.8.19 supports up to Paris; Cancun needs 0.8.24). The bytecode
  hashes in the manifest predate this fix and the current sources — regenerate
  them from one build commit before signing.
- Tests passed (19/19 lifecycle, 6/6 fork, 3/3 layer, 49/49 three-right in the
  preview) are not an independent audit.
