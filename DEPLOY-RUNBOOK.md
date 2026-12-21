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
| Funding address (`EWB_FUNDING_ADDRESS`, USDC holder approved to the bridge) | **OPEN** — the **lender** is a separate, named address; `0xc82A…46cf` is the **borrower** (it wants the loan and receives the USDC), not the lender. Read the lender's USDC balance and allowance before `finance` | |
| Extension ceiling (365 days kept, or 730 days allowed) | **OPEN** | |
| Guardian (administrator stays guardian, or a separate one) | **OPEN** | |
| Excess recovery above the outstanding claim (`excessUsdc`) | **OPEN** | |

## 0b. Gas funding — the owner's plan

Owner's plan: **fund the deployer wallet `0xc82A…46cf` with 2 ETH** (not sent
by this runbook; the owner sends it from their own wallet). Balance would then
be 2.000193227 ETH (today 0.000193226908279146 ETH at block 26676702).

The 2 ETH is gas only. It buys no tokens, creates no approval and implies no
loan. It is far more than the measured need:

| Estimate (block 26676610, Foundry 1.11.0, 1.3× multiplier included) | Gas | ETH at the read fee |
| --- | ---: | ---: |
| Four creations | 9,460,346 | 0.000404 (at 0.0427 gwei) |
| Whole script: creations + configuration | 12,938,023 | 0.001105 (at 0.0854 gwei max fee) |

2 ETH covers 12,938,023 gas up to **~154.6 gwei** per gas (about 1,800× the
dry run's max fee of 0.08544 gwei), leaving ~1.9989 ETH for the later steps
(ERC-6551 account creation through the registry, `setTokenTiers`,
`reserveRight`, the account lien and the three `bindAndFinance` transactions),
which are not in the script estimate and will be measured separately. Any ETH
not spent stays in the wallet; it is not a commitment to deploy.

## 0c. The 2 ETH gas top-up — three routes to investigate (not approved actions)

The 2 ETH top-up is the owner's own arrangement and is not an EWB transaction.
The wallet `0xc82A…46cf` is the **borrower**; it is not the EWB lender. These
three routes are approved for **investigation only** — nothing applied for,
signed or borrowed yet, and this is not financial advice:

1. **Liquidium** — ETH-denominated loan against a supported Ethereum NFT, with
   escrow-style collateral; WETH can be unwrapped to ETH.
2. **Gondi** — peer-to-peer NFT lending with escrow; eligibility and whether a
   lender offers 2 ETH must be checked per collection.
3. **Nexo** — crypto-backed credit using eligible assets; **not** an NFT escrow
   loan, and the currency offered must be checked.

Rules while investigating, to keep the EWB collateral clean:

- **Never pledge 4283, 5919 or 6037** — they are the three EWB rights. If an
  NFT is pledged, it is **6234** (the spare, unused token), and only after
  deciding it is not needed for an EWB reservation while the loan stands.
- No wallet keys, seed phrase or unrestricted contract permissions to anyone;
  the escrow holds the token, not the keys.
- One token in one escrow only, no double pledge; verify the escrow/contract
  address and the repayment, fee and liquidation terms before signing anything.
- The loan is small (2 ETH) and short-term; a repayment source and date must be
  agreed before drawing, since the borrower wallet holds ~1.32 USDC and no
  other confirmed funds.
- 2 ETH is the planned top-up, not the measured gas spend (0.001105 ETH for
  deploy and configuration at the recorded fee); the rest stays in the wallet
  unless repaid to the lender.

Status of the escrow route: **not yet checked on either platform.** The
collection `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4` ("Exposed Walls
Banksy", symbol EWB, ERC-721, 681 tokens) is not on Liquidium's public list,
and Gondi's public collection registry has no indexed entry found — eligibility,
available principal, terms and the lender's escrow address are all still
unconfirmed. Nothing is approved or transferred: the check needs a read-only
query (Gondi's public GraphQL collection registry, or Liquidium's collection
lookup) before any NFT approval.

The intended arrangement, once a lender offers it: the escrow holds **token 6234** (the collection `0x0c06…e3A4`), the lender disburses **2 ETH (or WETH,
unwrapped) to the borrower's wallet `0xc82A…46cf`** for gas, and the borrower
repays the agreed amount by the agreed date; defaulting loses 6234. No keys are
given, and 4283 / 5919 / 6037 stay untouched.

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
