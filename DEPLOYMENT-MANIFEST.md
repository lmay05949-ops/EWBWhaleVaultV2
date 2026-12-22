# Deployment manifest — the four fresh contracts

Status: **HOLD**. This manifest and the executable script below prepare the
deployments; they are not a deployment and authorise no transaction. No wallet
is connected and nothing is signed or sent.

The four fresh contracts are source and tests only (Forge 113/113 on commit
`aa9c999`, job `156313290406`, Mainnet fork block 26673117; source baseline
`b612090`). The existing verified vault `0x7048…07529` and bridge
`0xb414…BA57` are **not** substituted for them.

Executable deployment: `script/DeployFresh.s.sol` deploys the four contracts in
the order below, sets the tier floors and wires them. Dry run verified in
preflight job `156313290444` (no key, no transaction). Commands:

- Dry run: `EWB_SIMULATE_FUND=true forge script script/DeployFresh.s.sol:DeployFresh --rpc-url <RPC_URL> --sender 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf -vv`
- Real run (writes to Mainnet; sender must be the administrator and funded):
  `forge script script/DeployFresh.s.sol:DeployFresh --rpc-url <RPC_URL> --private-key $KEY --broadcast`
  with env `EWB_MAX_PER_LOCK_USDC` (**required — no default**, an
  owner-approved lending parameter), and optional `EWB_FUNDING_ADDRESS`
  (if unset the script emits `Skipped` and the bridge cannot finance until
  `setFundingAddress` is called), `EWB_LTV_BPS` (8100 = 81%, owner-set; the
  bridge constructor's own default is 3000 and the script overrides it),
  `EWB_MAX_DEVIATION_BPS` (500, set explicitly by the script), `EWB_TERM_SECONDS` (730 days),
  `EWB_ORACLE_FEED` (recorded Chainlink feed). The script checks
  `block.chainid == 1` and, outside simulation, that the sender is the
  administrator; it validates each parameter (LTV 1–10000, deviation 1–10000,
  term > 0, cap > 0). The CI dry run supplies cap 100,000 USDC
  (`100000000000`) as its input; the value used on a real run is the owner's
  approved value.

After deployment the preflight checks the exact configured values against the
approved expectations (`EXPECT_LTV_BPS`, `EXPECT_MAX_PER_LOCK_USDC`,
`EXPECT_TERM_SECONDS`, `EXPECT_MAX_DEVIATION_BPS`, defaulting in CI to 8100 /
100000000000 / 63072000 / 500): each prints PASS or FAIL once
`BRIDGE_ADDRESS` is supplied.

Bridge/oracle interface: `EWBCreditBridge` detects the fresh tiered oracle by
its `TIER_COUNT()` getter and prices each token against its own tier floor
(`vault.tokenTiers(tokenId)` → `oracle.getTierFloorETH(tier)`), checking
`vault.calculateFaceValue([tokenId])` within ±5% of that floor; a stale or
missing floor reverts `Unavailable()` (bubbled from the oracle). The old
single-floor oracle path is kept for an oracle without `TIER_COUNT()`.

## 1. Deployment order and constructor arguments

Deploy all four from the agreed administrator wallet
`0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` — the credit bridge's `owner` is
`msg.sender` (it has no `transferOwnership`), and the vault's and oracle's
owners are that constant, so one creator keeps every Etherscan record together.

| # | Contract | Source | Constructor | Arguments |
| --- | --- | --- | --- | --- |
| 1 | `EWBTokenBoundAccount` | `contracts/EWBTokenBoundAccount.sol` | `constructor()` | none. Deploy first: the vault's constructor refuses an implementation with no code. |
| 2 | `EWBFloorOracleFresh` | `contracts/EWBFloorOracleFresh.sol` | `constructor(address ethUsdFeed_)` | the Chainlink ETH/USD aggregator read from the live oracle's `ETH_USD_FEED()` (preflight §2 below). The constructor refuses an address with no code and a feed with more than 18 decimals. |
| 3 | `EWBWhaleVaultLifecycle` | `contracts/EWBWhaleVaultLifecycle.sol` | `constructor(address oracle_, address accountImplementation_)` | `oracle_` = fresh oracle from #2; `accountImplementation_` = implementation from #1. Both must have code. This is the vault `DeployFresh.s.sol` actually deploys; the earlier fresh vault (`EWBWhaleVaultFresh.sol`) is kept for its tests only and is not part of this deployment. |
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
   - `setMaxPerLockUsdc(amount agreed, > 0)` — the bridge default is unset
     (0), and `finance` reverts `NotConfigured` while it is 0; the deploy
     script has **no default** and requires `EWB_MAX_PER_LOCK_USDC` (owner
     approves 100,000 or 200,000 USDC).
   - `setLtvBps(8100)` (81%, owner-set; the bridge constructor default of 3000
     is overridden explicitly by the script), `setTermSeconds(730 days)`
     (default; set explicitly by the script),
     `setMaxDeviationBps(500)` (5%; set explicitly by the script and asserted
     against the approved expectation by the preflight).
   - All of these are owner-only and refused while USDC is outstanding.
3. **Lifecycle vault** (`EWBWhaleVaultLifecycle`, owner = administrator constant):
   - `setCreditBridge(bridge)` — one-time; requires the bridge to be a contract
     whose `whaleVault()` points back at the vault; it cannot be re-pointed.
4. **Tiers and binding**: for the agreed existing-token allocation (4283 →
   tier 1 / 22 ETH; 5919 and 6037 → tier 0 / 315 ETH; 6234 spare), the
   controlling route is reserve-first in `DEV-PIN.md`: after deployment,
   `reserveRight(1)`, `reserveRight(0)` ×2, open and fund the three canonical
   ERC-6551 accounts with their own WETH (22 / 315 / 315),
   `setTokenTiers([4283,5919,6037],[1,0,0])`, then `bindRight` once per
   reservation and token; then verify three lock IDs and 652 face. If fresh
   tokens are used instead, mint them and read the actual IDs from `Mint`
   events; never guess an ID. `lockTiers()` only after the tier assignment
   has been checked.

Wiring checks after configuration (read-only):

- vault: `owner() == 0xc82A…46cf`, `oracle() == oracle`, `tiersLocked() == false`,
  `creditBridge() == bridge`, `EXCLUDED_TOKEN_ID_A() == 636`,
  `EXCLUDED_TOKEN_ID_B() == 640`, `MAX_LOCK_FACE_ETH() == 700 ether`,
  `TOTAL_CREDIT_ETH() == 6391 ether`, `SNAPSHOT_MAX_DEV_BPS() == 500`.
- bridge: `owner() == 0xc82A…46cf`, `vault() == vault`,
  `whaleVault() == vault`, `oracle() == oracle`, `usdc() == USDC`,
  `fundingAddress() == FUNDING`, `ltvBps() == 8100`,
  `maxPerLockUsdc() > 0`, `termSeconds() == 730 days`, `paused() == false`.
- oracle: `getTierFloorETH(0) == 315 ether`, `getTierFloorETH(1) == 22 ether`,
  both fresh (`readTierFloor(tier).available` / age within `manualFloorMaxAge`),
  and `getETHUSDPrice()` equals the live oracle's (`0x5a82…1bEe`) read.

## 3. Creation-bytecode hashes and the source commit

The script deploys `EWBTokenBoundAccount`, `EWBFloorOracleFresh`,
`EWBWhaleVaultLifecycle` and `EWBCreditBridge`; §7 lists the hashes read by
the read-only preflight on the recorded commits. `EWBWhaleVaultFresh` is the earlier fresh vault kept in
the repository for its tests; the script no longer deploys it. The Etherscan source verification must be done with
the exact solc 0.8.19, optimizer 200 runs, `evm_version = paris` settings
from `foundry.toml` (solc 0.8.19 supports up to Paris; Cancun needs 0.8.24).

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
   decimals. At the owner-set **81% LTV (8100 bps)** and the block 26673116
   price 1545.57 ETH/USD: a 315 ETH face is at most
   315 × 1545.57 × 0.81 = 394,352.19 USDC and a 22 ETH face is at most
   22 × 1545.57 × 0.81 = 27,542.06 USDC, each also subject to
   `maxPerLockUsdc`. `finance` also requires the oracle floor fresh and within
   ±5% of the per-token face and the lock active.

   Note: the 81% LTV leaves only 19% of the priced face as the liquidation
   buffer (at 315 ETH × 1545.57 = 486,854.55 USD, a 394,352 USDC loan is
   liquidated once the priced value falls below 394,352 USD, i.e. a ~19% price
   fall). The owner set this value; the contract accepts any LTV from 1 to
   10000 bps and locks it while USDC is outstanding.

## 5. Gas funding for the deployment wallet

Read-only preflight, job `156313290444` (commit `aa9c999`), at Mainnet block
`26673116`, gas price 72,095,424 wei (~0.0721 gwei):

| Deployment | `eth_estimateGas` (creation) |
| --- | ---: |
| `EWBTokenBoundAccount` | 787,299 |
| `EWBFloorOracleFresh` (arg: the Chainlink feed) | 951,749 |
| `EWBWhaleVaultLifecycle` (the number is the earlier `EWBWhaleVaultFresh` estimate, kept only as a placeholder — regenerate it from the exact deployment commit) | 3,305,752 |
| `EWBCreditBridge` (tiered-oracle fix) | 3,101,532 |
| **Total** | **8,146,332** |

At that gas price the four deployments cost **587,313,259,584,768 wei
(0.000587313 ETH)**. The administrator wallet held **193,226,908,279,146 wei
(0.000193227 ETH)** at the same block — a **shortfall of 394,086,351,305,622
wei (0.000394086 ETH)** for the four deployments alone. The deployment script
dry run (`script/DeployFresh.s.sol`, four deployments plus all configuration
calls, cap 100,000 USDC) estimated **11,239,387 gas** and
**0.001631215293401597 ETH** required at a max fee of 0.145133831 gwei. Fund
the deployment wallet (about 0.0017 ETH covers the script's deployments and
configuration at those estimates) before sending the first deployment; no USDC
is spent on gas.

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

The script is **not atomic**: each of the four deployments and each
configuration call is its own transaction, and a later revert does not roll
back earlier ones on Mainnet. Stop at the first failed transaction, record the
hash and block of every transaction before continuing, and re-read the getters
above against the addresses actually deployed.

**Broadcast-context check (job `156538064565`, commit `cb463db`, local
anvil Mainnet fork, Foundry 1.11.0, no real key, no Mainnet transaction):**
broadcast from a non-admin sender → `NotAdministrator`; broadcast from the
administrator with `EWB_SIMULATE_FUND=true` → `SimulationFlagDuringBroadcast`;
broadcast from the administrator without the flag → `ONCHAIN EXECUTION
COMPLETE & SUCCESSFUL`, four creations with code, and on the fork
`bridge.whaleVault()` = vault, `vault.creditBridge()` = bridge,
`bridge.termSeconds()` = `vault.LOCK_TERM()` = 31536000, both owners
`0xc82A…46cf`. `--resume` does not simulate the script again: with the flag
it completed without the script re-running (flag had no effect), so the gate
is decided at preparation time, in the broadcast context. Foundry 1.11.0's
`ForgeContext` numbers: dry run 5, broadcast 6, resume 7 (there is no
`Script` entry); the script refuses the flag in 6 and 7 and in any context
that is not positively 5.

Two gates run before `startBroadcast()` (in `DeployFreshRules`,
`test/DeployFreshGate.t.sol`):

- the sender must be the administrator `0xc82A…46cf` on every run, simulated
  or broadcast; `EWB_SIMULATE_FUND=true` only deals the simulated sender
  1 ETH and is refused in a broadcast run (`SimulationFlagDuringBroadcast`,
  read from Foundry's `isContext(ScriptBroadcast)`);
- `EWB_TERM_SECONDS`, when set, must equal `63072000` (730 days), the vault's
  `LOCK_TERM()`; any other value reverts `InvalidConfig`.

After `vault.setCreditBridge(bridge)` the script reads the links back and
reverts `LinkMismatch`/`TermMismatch` unless `bridge.vault()`,
`bridge.whaleVault()` and `vault.creditBridge()` agree and
`bridge.termSeconds() == vault.LOCK_TERM()`.

## 7. Preflight readings (recorded)

Latest recorded reading — commit **`b2bca7a`** on `main` (gate fixes verified):
Forge **138/138** (11 suites), job `156514513801`, fork block 26676064;
preflight job `156514513287`, block **26676064**, timestamp **1797823643**,
0 failures, dry run `SIMULATION COMPLETE` (script gas 12,812,101, required
0.00116108922210642 ETH at max fee 0.09062442 gwei). Predicted addresses
unchanged: `EWBTokenBoundAccount` `0xCe3f…f0FC`, `EWBFloorOracleFresh`
`0xFa12…22D6`, `EWBWhaleVaultLifecycle` `0xD0f2…6288`, `EWBCreditBridge`
`0xb84F…0C99`. Creation-bytecode hashes:
`EWBTokenBoundAccount` `d5e91c73a5cd81d1e7cf8b8b1d495328332e142e33d8a974788b076aeab1f449`
(5,250 bytes), `EWBFloorOracleFresh`
`fb11d2a5bfa390771484dd588d34746a2f6a767fdacbbbea259a64ec5678427f`
(4,194 bytes), `EWBWhaleVaultLifecycle`
`4b359eba8c3e9abf954147e99c433c5f80d36b5541de6100711b2f702d940c8c`
(18,130 bytes), `EWBCreditBridge`
`5e40539d566dabdd122e530d524a046685028f34768cd335979946c337863fa6`
(14,416 bytes), `EWBBackingVerifier`
`c23ed148fcc29de430265bd8f22f71ba3338fb3dfe1d8cb63311e1b9a71cff1b`
(3,140 bytes). In this run the preflight printed
`EWBWhaleVaultLifecycle deployment gas estimate = Unavailable` and
therefore `deployer ETH cover = Unavailable`: the vault constructor requires
the account implementation to have code (`AccountImplementationNotDeployed`
otherwise) and the recorded predicted implementation has no code at the
pinned block, so the standalone `eth_estimateGas` reverted. The preflight now
uses WETH as a code-bearing placeholder argument for that estimate only
(labelled gas only); the broadcast run is unaffected, since the script
deploys the implementation first. Record the next run's figure here — until
then use the script dry run total (12,812,101 gas) as the bound.

Earlier recorded reading — commit **`10f311c`** on `main` (helper-split deploy
script, now compiling): Forge **126/126**, job `156508530031` (fork block
26675985); preflight job `156508530798`, block **26675985**, timestamp
**1797822695**, 0 failures; the deployment script dry run simulated with
`EWB_SIMULATE_FUND=true`, `--sender 0xc82A…46cf`, `EWB_LTV_BPS=8100`,
`EWB_MAX_DEVIATION_BPS=500`, `EWB_MAX_PER_LOCK_USDC=100000000000`,
`EWB_TERM_SECONDS=31536000`, funding skipped. Predicted addresses unchanged:
`EWBTokenBoundAccount` `0xCe3f…f0FC`, `EWBFloorOracleFresh` `0xFa12…22D6`,
`EWBWhaleVaultLifecycle` `0xD0f2…6288`, `EWBCreditBridge` `0xb84F…0C99`.
Estimated script gas 12,812,101; required 0.001596296408695668 ETH (max fee
0.124592868 gwei, base fee 0.062296425 gwei). Creation-bytecode hashes at
this commit: `EWBTokenBoundAccount` `d5e91c73…1f449` (5,250 bytes),
`EWBFloorOracleFresh` `fb11d2a5…8427f` (4,194 bytes),
`EWBWhaleVaultLifecycle` `4b359eba…940c8c` (18,130 bytes; recorded at
`b2bca7a` above — this reading's package listed `EWBWhaleVaultFresh` instead
of the lifecycle vault), `EWBCreditBridge` `5e40539d…63fa6` (14,416 bytes),
`EWBBackingVerifier` `c23ed148…cff1b` (3,140 bytes). Foundry 1.11.0.

Earlier recorded reading — job `156313290444`, commit `aa9c999`, Mainnet block
**26673116**, timestamp **1797788087**, chain id 1, 0 failures. No wallet, no
key, no transaction; the deployment script dry run in the same job simulated
successfully (cap 100,000 USDC, deviation 500 explicit, funding skipped).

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
  bytecode`, solc 0.8.19, optimizer 200 runs, `evm_version = paris`) — the
  table below predates the current sources and must be regenerated from one
  build commit:

| Contract | Creation bytecode size | sha256 |
| --- | ---: | --- |
| `EWBTokenBoundAccount` | 3,398 bytes | `7f45c44db412e50bcfdb129fd72e87e848706d267a687d112bb26b05cb302ac6` |
| `EWBFloorOracleFresh` | 4,194 bytes | `fb11d2a5bfa390771484dd588d34746a2f6a767fdacbbbea259a64ec5678427f` |
| `EWBWhaleVaultFresh` | 15,247 bytes | `076d6906d6ff17c3f64b6dda98327141f5bb03ae2eaf5b88b0f0ecd3d66cfbcf` |
| `EWBCreditBridge` (tiered-oracle fix, current) | 13,649 bytes | `ed107479d955486fda50a0c1310ab52515ee4469b62fbb21f09e89ced85706e1` |
| `EWBBackingVerifier` (optional helper) | 3,140 bytes | `c23ed148fcc29de430265bd8f22f71ba3338fb3dfe1d8cb63311e1b9a71cff1b` |

  (`EWBCreditBridge` before the tiered-oracle fix was 12,248 bytes,
  `50bb242746b22abc118b4a2a396c28e15783dc6e8f7a593f3b7fd39ebb5346ec` — do not
  deploy that older bytecode: it cannot price against the fresh oracle.)

- Deployment script dry run (simulation only, sender `0xc82A…46cf` at block
  26673041): it returns these **predicted** addresses, which depend on the
  sender's nonce at the real run and are not deployed contracts yet:
  - `EWBTokenBoundAccount` `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC`
    (matches the earlier recorded prediction),
  - `EWBFloorOracleFresh` `0xFa12db4D7bB6b83e9B340FDE4a9A7281787a22D6`,
  - `EWBWhaleVaultFresh` `0xD0f26c26D259F546F0366c4a413Dc377577B6288`,
  - `EWBCreditBridge` `0xb84F3d5255d7a6a4cC627672Fc3AeE7E05fB0C99`.
  Dry-run estimate: 11,239,387 gas; required 0.001631215293401597 ETH at max
  fee 0.145133831 gwei (see §5 for the shortfall against the wallet).

- Gas estimates and deployer cover: see §5 (block 26673116, gas price
  72,095,424 wei, total 8,146,332 gas for the four creations, shortfall
  0.000394086 ETH; script dry run 11,239,387 gas and 0.001631215293401597 ETH
  including configuration). The oracle and vault estimates used placeholder
  constructor arguments that have code (the live oracle `0x5a82…1bEe`; WETH
  for the implementation) — gas only, not the deployment arguments; real
  addresses are those in §1.
- Deployer / borrower `0xc82A…46cf` at this block: ETH balance
  193,226,908,279,146 wei (0.000193227 ETH); USDC balance 1,324,975 base units
  (1.324975 USDC).
- Fresh vault, corrected bridge and funding address: **NOT DEPLOYED** (no
  addresses supplied).
- Loan-size ceiling at this block's oracle price (a computed bound, not a
  quote): at the owner-set 81% LTV (8100 bps), a 315 ETH face is at most
  315 × 1545.57 × 0.81 = 394,352.19 USDC and the 22 ETH face at most
  22 × 1545.57 × 0.81 = 27,542.06 USDC, each also subject to
  `maxPerLockUsdc`.

The existing verified route (context only): `0x7048…7529` owner `0xc82A…46cf`,
`tiersLocked()` true, `lockCount()` 0, `creditBridge()` `0x6EF4…9D41`;
`0xb414…BA57` `whaleVault()` `0x2E4C…738D`.

## 8. What still blocks the first transaction

Owner approvals, recorded here as explicit decisions (none of them is made by
code or by CI values):

| Decision | Status | Where it lives |
| --- | --- | --- |
| Per-lock USDC cap | **APPROVED — 200,000 USDC per lock** (`200000000000`); the CI's 100,000 USDC dry-run input is superseded | `EWB_MAX_PER_LOCK_USDC` |
| Funding address (liquidity provider) | **OPEN** — the lender is a separate named address; `0xc82A…46cf` is the borrower, not the lender. Its USDC balance and bridge allowance must be read before `finance` | `EWB_FUNDING_ADDRESS`, `setFundingAddress`, USDC `approve` |
| Extension ceiling | **OPEN** — whether an extension is allowed at all, and whether the maximum stays 365 days or may reach 730 days (`MAX_LOCK_TERM`) | `extendLoan`, `MAX_LOCK_TERM` |
| Guardian | **OPEN** — the administrator stays guardian, or a separate guardian is appointed | `EWB_GUARDIAN_ADDRESS`, `setGuardian` |
| Excess recovery | **OPEN** — who receives recovery above the outstanding claim (`excessUsdc`) | `recordRecovery` |

1. **Funding address decision (owner)**: name `FUNDING`, set it with
   `setFundingAddress` (or by the script's `EWB_FUNDING_ADDRESS`), and read its
   USDC balance and allowance to the bridge. The administrator wallet is not
   assumed to be the liquidity provider.
2. **Per-lock cap decision (owner)**: the script has **no default** for
   `EWB_MAX_PER_LOCK_USDC`; the owner approves either 100,000 USDC
   (`100000000000`) or 200,000 USDC (`200000000000`), or another value. CI's
   dry run uses 100,000 USDC. **LTV is set to 81% (8100 bps)** — owner's
   choice, set explicitly by the script (the constructor's 3000 default is
   overridden); term 365 days; max deviation 500 bps (5%); all checked in
   post-deployment verification. With 81% LTV the per-lock cap binds first:
   the 315 ETH rights cap at 394,352 USDC by LTV and at the cap chosen
   (100,000 or 200,000 USDC).
3. **Gas funding**: the deployment wallet must hold enough ETH (it is short
   0.000394086 ETH for the four creations at block 26673116; the script dry
   run estimates 0.001631215293401597 ETH for the four creations plus
   configuration).
4. **Review**: the exact constructor arguments and the four creation bytecodes
   above must be reviewed and each transaction simulated before signing;
   nothing is signed or sent until then, and no guessed token ID is reserved,
   bound or locked.
