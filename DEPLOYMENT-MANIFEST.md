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

Read-only preflight, job `156302486147` (commit `786103e`), at Mainnet block
`26672957`, gas price 71,320,543 wei (0.0713 gwei):

| Deployment | `eth_estimateGas` (creation) |
| --- | ---: |
| `EWBTokenBoundAccount` | 787,299 |
| `EWBFloorOracleFresh` (arg: the Chainlink feed) | 951,749 |
| `EWBWhaleVaultFresh` (args: live oracle + WETH as placeholders, see §7) | 3,305,752 |
| `EWBCreditBridge` | 2,796,452 |
| **Total** | **7,841,252** |

At that gas price the four deployments cost **559,242,350,439,836 wei
(0.000559242 ETH)**. The administrator wallet held **193,226,908,279,146 wei
(0.000193227 ETH)** at the same block — a **shortfall of 366,015,442,160,690
wei (0.000366015 ETH)** before the first transaction. The owner-only
configuration calls (about 12 transactions, each roughly 45,000–90,000 gas) are
on top and are not included in that total. Fund the deployment wallet before
sending the first deployment; no USDC is spent on gas.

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

Read-only preflight job `156302486147`, commit `786103e`, Mainnet block
**26672957**, timestamp **1797786179**, chain id 1, 0 failures. No wallet, no
key, no transaction.

- Fixed contracts have code: registry `0x0000…5758` (571 bytes), collection
  `0x0c06…e3A4` (12,260 bytes), WETH `0xC02a…6Cc2` (3,124 bytes), USDC
  `0xA0b8…eB48` (2,186 bytes), live oracle `0x5a82…1bEe` (6,404 bytes);
  USDC decimals 6; WETH symbol "WETH".
- Collection: owner `0xCbe253E5363C13bff96974BDA6fA0cc25D949696`, unpaused,
  `totalSupply()` 681, `tokenPoolCount()` 9,319.
- Chainlink ETH/USD feed (read from the live oracle's `ETH_USD_FEED()`):
  `0x5f4eC3Df9cbd43714FE2740f5e3616155c5b8419`, decimals 8, description
  "ETH / USD". This is the constructor argument for `EWBFloorOracleFresh`.
- Live oracle `0x5a82…1bEe` at this block: `getETHUSDPrice()`
  1545.57 (18 dec), floor 4.29 ETH, `manualFloorSetAt()` 1797585323 (age
  200,856 s < `manualFloorMaxAge()` 604,800, fresh), `chainlinkMaxAge()` 3600.
  `getTierFloorETH(0..3)` and `maxManualFloorNoTwap()` read `Unavailable` on
  the live oracle (no per-tier getters there).
- Creation-bytecode hashes (sha256 of `forge inspect <file>:<Contract>
  bytecode`, solc 0.8.19, optimizer 200 runs, `evm_version = cancun`; source
  identical since Forge passed 105/105 on `7358c5b`):

| Contract | Creation bytecode size | sha256 |
| --- | ---: | --- |
| `EWBTokenBoundAccount` | 3,398 bytes | `7f45c44db412e50bcfdb129fd72e87e848706d267a687d112bb26b05cb302ac6` |
| `EWBFloorOracleFresh` | 4,194 bytes | `fb11d2a5bfa390771484dd588d34746a2f6a767fdacbbbea259a64ec5678427f` |
| `EWBWhaleVaultFresh` | 15,247 bytes | `076d6906d6ff17c3f64b6dda98327141f5bb03ae2eaf5b88b0f0ecd3d66cfbcf` |
| `EWBCreditBridge` | 12,248 bytes | `50bb242746b22abc118b4a2a396c28e15783dc6e8f7a593f3b7fd39ebb5346ec` |
| `EWBBackingVerifier` (optional helper) | 3,140 bytes | `c23ed148fcc29de430265bd8f22f71ba3338fb3dfe1d8cb63311e1b9a71cff1b` |

- Gas estimates and deployer cover: see §5 (block 26672957, gas price
  71,320,543 wei, total 7,841,252 gas, shortfall 0.000366015 ETH). The
  oracle and vault estimates used placeholder constructor arguments that have
  code (the live oracle `0x5a82…1bEe`; WETH for the implementation) — gas
  only, not the deployment arguments; real addresses are those in §1.
- Deployer / borrower `0xc82A…46cf` at this block: ETH balance
  193,226,908,279,146 wei (0.000193227 ETH); USDC balance 1,324,975 base units
  (1.324975 USDC).
- Fresh vault, corrected bridge and funding address: **NOT DEPLOYED** (no
  addresses supplied).
- Loan-size ceiling at this block's oracle price (a computed bound, not a
  quote): a 315 ETH face at 3000 bps LTV is at most
  315 × 1545.57 × 0.30 = 146,056.365 USDC; the 22 ETH face at 3000 bps is at
  most 10,200.762 USDC, each also subject to `maxPerLockUsdc`.

The existing verified route (context only): `0x7048…7529` owner `0xc82A…46cf`,
`tiersLocked()` true, `lockCount()` 0, `creditBridge()` `0x6EF4…9D41`;
`0xb414…BA57` `whaleVault()` `0x2E4C…738D`.

## 8. What still blocks the first transaction

1. A funding address must be named (`FUNDING`) and its USDC balance and
   allowance to the bridge read and confirmed.
2. `maxPerLockUsdc`, the LTV, term and approved loan principals must be
   confirmed by the owner.
3. The deployment wallet must hold enough ETH (it is short 0.000366015 ETH for
   the four deployments alone at block 26672957, plus the configuration gas).
4. The exact constructor arguments and the four creation bytecodes above must be
   reviewed and each transaction simulated before signing; nothing is signed or
   sent until then.
