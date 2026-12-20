# Deployment manifest — the four fresh contracts

Status: **HOLD**. This manifest prepares the deployments; it is not a
deployment and authorises no transaction. No wallet is connected and nothing is
signed or sent.

The four fresh contracts are source and tests only (Forge 105/105 on commit
`7358c5b`, job `156290551720`, Mainnet fork block 26672777; only scripts and
docs changed after that commit). The existing verified vault
`0x7048…07529` and bridge `0xb414…BA57` are **not** substituted for them.

## 1. Deployment order and constructor arguments

Deploy all four from the agreed administrator wallet
`0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` — the credit bridge's `owner` is
`msg.sender` (it has no `transferOwnership`), and the vault's and oracle's
owners are that constant, so one creator keeps every Etherscan record together.

| # | Contract | Source | Constructor | Arguments |
| --- | --- | --- | --- | --- |
| 1 | `EWBTokenBoundAccount` | `contracts/EWBTokenBoundAccount.sol` | `constructor()` | none. Deploy first: the vault's constructor refuses an implementation with no code. |
| 2 | `EWBFloorOracleFresh` | `contracts/EWBFloorOracleFresh.sol` | `constructor(address ethUsdFeed_)` | the Chainlink ETH/USD aggregator read from the live oracle's `ETH_USD_FEED()` (preflight §2 below). The constructor refuses an address with no code and a feed with more than 18 decimals. |
| 3 | `EWBWhaleVaultFresh` | `contracts/EWBWhaleVaultFresh.sol` | `constructor(address oracle_, address accountImplementation_)` | `oracle_` = fresh oracle from #2; `accountImplementation_` = implementation from #1. Both must have code. |
| 4 | `EWBCreditBridge` | `contracts/EWBCreditBridge.sol` | `constructor()` | none. Deploy from the administrator wallet so the bridge's `owner` is the administrator. |

Optional (read helper, no role in the four): `EWBBackingVerifier(address
implementation)` — constructor argument is #1's address.

## 2. Post-deployment configuration (owner-only, in this order)

1. **Fresh oracle** (`EWBFloorOracleFresh`, owner = administrator constant):
   - `setTierFloor(0, 315 ether)` (EPIC), `setTierFloor(1, 22 ether)`
     (SUPER_RARE); optionally `setTierFloor(2, 10 ether)`,
     `setTierFloor(3, 1 ether)`.
   - Defaults on deployment: `manualFloorMaxAge` 604800 s,
     `maxManualFloorNoTwap` 500 ETH (covers the 315 ETH floor),
     `chainlinkMaxAge` 3600 s, `twapSource` zero. No TWAP source is set; no
     TWAP cross-check applies until one is.
2. **Credit bridge** (`EWBCreditBridge`, owner = deployer = administrator):
   - `setVault(freshVault)` — **first**: the vault's `setCreditBridge` later
     reads `bridge.whaleVault()`, which returns `vault`.
   - `setOracle(freshOracle)`, `setUsdc(0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48)`,
     `setFundingAddress(FUNDING)` (owner-supplied; see §4).
   - `setMaxPerLockUsdc(amount agreed, > 0)` — the repo default is unset (0),
     and `finance` reverts `NotConfigured` while it is 0; choose and confirm
     the per-loan cap (for example `100_000e6` = 100,000 USDC).
   - `setLtvBps(3000)` (constructor default; discretionary — confirm),
     `setTermSeconds(365 days)` (default; confirm),
     `setMaxDeviationBps(500)` (default; confirm).
   - All of these are owner-only and refused while USDC is outstanding.
3. **Fresh vault** (`EWBWhaleVaultFresh`, owner = administrator constant):
   - `setCreditBridge(bridge)` — one-time; requires the bridge to be a contract
     whose `whaleVault()` points back at the vault; it cannot be re-pointed.
4. **Tiers** (after minting the three NFTs and reading their actual IDs):
   `vault.setTokenTiers([id1, id2, id3], [1, 0, 0])`, optionally
   `vault.lockTiers()` to freeze the table.

Wiring checks after configuration (read-only):

- vault: `owner() == 0xc82A…46cf`, `oracle() == oracle`, `tiersLocked() == false`,
  `creditBridge() == bridge`, `EXCLUDED_TOKEN_ID_A() == 636`,
  `EXCLUDED_TOKEN_ID_B() == 640`, `MAX_LOCK_FACE_ETH() == 700 ether`,
  `TOTAL_CREDIT_ETH() == 6391 ether`, `SNAPSHOT_MAX_DEV_BPS() == 500`.
- bridge: `owner() == 0xc82A…46cf`, `vault() == vault`,
  `whaleVault() == vault`, `oracle() == oracle`, `usdc() == USDC`,
  `fundingAddress() == FUNDING`, `ltvBps() == 3000`,
  `maxPerLockUsdc() > 0`, `termSeconds() == 365 days`, `paused() == false`.
- oracle: `getTierFloorETH(0) == 315 ether`, `getTierFloorETH(1) == 22 ether`,
  both fresh (`readTierFloor(tier).available` / age within `manualFloorMaxAge`),
  and `getETHUSDPrice()` equals the live oracle's (`0x5a82…1bEe`) read.

## 3. Creation-bytecode hashes and the source commit

See §7 for the hashes printed by the read-only preflight on the recorded
commit. The four contracts' source is unchanged since Forge passed 105/105 on
`7358c5b`; commits after it changed `scripts/`, docs and workflows only. The
Etherscan source verification must be done with the exact solc 0.8.19,
optimizer 200 runs, `evm_version = cancun` settings from `foundry.toml`.

## 4. USDC funding address, lending liquidity and approval

The bridge moves USDC only from the configured `fundingAddress` by
`USDC.transferFrom(fundingAddress, borrower, principalUsdc)` inside
`finance`. The administrator wallet is **not** a funding address by default: at
block 26672930 it held 1.324975 USDC.

Before the first `finance` call:

1. Name the funding address (`FUNDING`) and set it with
   `setFundingAddress(FUNDING)` (owner-only, refused while outstanding).
2. `USDC.balanceOf(FUNDING)` must cover the approved principal(s) — read it and
   record the value; a read that fails prints `Unavailable`, never 0.
3. The funding address must approve the bridge: USDC `approve(bridge, amount)`
   sent **from** the funding address. Payment is pulled in `finance`, so the
   allowance must exist before `finance`, and the bridge checks
   `balanceOf(funding)` and reverts `InsufficientFacilityUsdc` if short.
4. The approved principal for each loan must be at or below the LTV cap:
   `maxCreditUsdc = faceETH × ETH/USD / 1e18 × ltvBps / 10000` at 6 USDC
   decimals (for a 315 ETH face at 3000 bps and 1537.52 ETH/USD that is
   145,295.92 USDC ceiling before the per-lock cap), and at or below
   `maxPerLockUsdc`. `finance` also requires the oracle floor fresh and within
   ±5% of the per-token face and the lock active.

## 5. Gas funding for the deployment wallet

The administrator wallet held **0.000193226908279146 ETH** at block 26672930.
At the preflight's gas price that is not enough for four deployments plus the
configuration calls — see §7 for the gas estimate and the shortfall. Fund the
deployment wallet before sending the first deployment; the gas for the
owner-only configuration calls (about 12 transactions, each roughly 45,000–90,000
gas) is separate from the contract deployments and must also be covered. No
USDC is spent on gas.

## 6. After each transaction

Record the transaction hash, block, status and from/to, then re-read:

- after #1: `eth_getCode(implementation) > 0`;
- after #2: `oracle.ethUsdFeed()` equals the Chainlink feed and
  `getETHUSDPrice()` matches the live oracle read;
- after #3: `vault.owner()`, `vault.oracle()`, `vault.accountImplementation()`,
  `vault.tiersLocked() == false`, `vault.lockCount() == 0`;
- after #4: `bridge.owner()`, `bridge.whaleVault()`, `bridge.ltvBps()`,
  `bridge.termSeconds()`, `bridge.usdcDecimals() == 6`;
- after each setter: the getter returns the set value (oracle floor, bridge
  vault/oracle/usdc/funding/ltv/cap/term, vault `creditBridge`).

## 7. Preflight readings (recorded)

To be filled from the preflight job run recorded below; the preflight is
read-only (no wallet, no transaction).
