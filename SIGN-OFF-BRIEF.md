# Sign-off brief — copy this to ChatGPT for the sign-off and unsigned transaction JSON

Read-only brief. Nothing signed, deployed, broadcast or approved. Give this
whole file to ChatGPT; it holds the facts it needs to (a) write the sign-off
statement and (b) produce the unsigned transaction JSON for the owner to
inspect before signing.

## 1. What to produce

1. A short **sign-off statement** the owner can approve: what is authorised
   (the creation of the contracts and the owner configuration calls listed
   below), what is not (no financing draw, no lock, no Circle acceptance, no
   liquidation), and the conditions still open.
2. An **unsigned transaction JSON**: one entry per transaction, chain 1, in the
   order below, with these fields: `chainId`, `from`, `to` (null for a
   creation), `value` (0), `nonce`, `gasLimit`, `maxFeePerGas`,
   `maxPriorityFeePerGas`, `data`.
   - Rules: **do not invent** calldata, addresses, gas, nonces, amounts or
     transaction hashes. Where a value is not yet known put `null` and name the
     read that fills it: `nonce` = a live read just before signing; `gasLimit` =
     `eth_estimateGas` at signing plus the owner's buffer; fees = the owner's
     explicit tip and max fee; `data` = the creation bytecode from `forge build`
     at the stated commit, concatenated with `cast abi-encode` of the
     constructor arguments listed below. No selector or hex string may be
     guessed.
   - **Etherscan does not host unsigned transactions**: a transaction appears
     on Etherscan only after it is signed and broadcast. Signing is in the
     owner's own wallet (Ballet cold wallet); nobody here can sign.

## 2. Facts

| Item | Value |
| --- | --- |
| Chain | Ethereum Mainnet, chain ID 1 |
| Owner / deployer / beneficiary | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| Public source | github.com/lmay05949-ops/EWBWhaleVaultV2, branch `ring-fence-777` (latest commits `4bc4c2c`, `91c39f0`, this brief's commit) |
| Private harness | github.com/lmay05949-ops/EWB-Lock-Adapter, branch `verify/selective-layer-fork` |
| Compiler | solc 0.8.19, optimizer runs 200, `evm_version = "paris"`, `via_ir = false` (repo `foundry.toml`). solc 0.8.19 supports up to Paris — Cancun needs 0.8.24; Paris bytecode deploys and runs on Mainnet. The Cloud Build harness builds the tests with paris / via_ir true — test-only, not the deploy build. |
| Tests | Cloud Build preview: 77 passed, 0 failed at fork block 26680377 — lifecycle 19, fresh-lock fork 6, selective-layer 3, three-right 49. Tests are not an audit. |
| Verified logs | https://ewb-lock-adapter-k43i--preview.freemilk.app/verification.json |
| Sign page | https://ewb-lock-adapter-k43i--preview.freemilk.app/deploy-sign |

Fixed addresses: USDC `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48`; collection
`0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4`; ERC-6551 registry
`0x000000006551c19487814612e58FE06813775758`; Chainlink ETH/USD feed
`0x5f4eC3Df9cbd43714FE2740F5E3616155c5b8419`; verified legacy vault
`0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529`; its oracle
`0x5a82a37899219f58cBd21D7F1873554eb5A21bEe`.
The collateral is **native ETH**; no wrapped token is read by the deploy stack.

## 3. The agreed configuration — Option A, default-only enforcement

| Term | Agreed |
| --- | --- |
| Route | Atomic Token (`ForkUsdcGorilla`) |
| Deed rights | 9332, 9246, 8949 (636 and 640 excluded) |
| Face valuation | 652 ETH (22 / 315 / 315) — 630 ETH is the old clone's two-lock record, a separate face |
| Backing target | 22 + 315 + 315 native ETH, individually segregated in the three ERC-6551 accounts (never pooled) |
| Initial lock | 730 days |
| Extension ceiling | 1,095 days total |
| Requested facility | 1,000,000 USDC, USDC only |
| Liquidation trigger | verified overdue financing default only; no price trigger |
| Beneficiary | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| Borrowing | Deferred |

$1,000,000 allocation at 81 % LTV and about $1,893.51 per ETH: 9332 $483,128.83,
9246 $483,128.83, 8949 $33,742.34. Per-lock USDC cap: at least 483,128.84 USDC
(owner-set on the bridge; the 200,000 default is insufficient).

## 4. The four creation transactions (lifecycle stack), in order

| # | Creation (data = bytecode + abi-encode of these args) | Args | Value |
| --- | --- | --- | --- |
| 1 | `EWBTokenBoundAccount()` | none | 0 |
| 2 | `EWBFloorOracleFresh(address)` | `0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419` | 0 |
| 3 | `EWBWhaleVaultLifecycle(address,address)` | (#2 oracle, #1 implementation) | 0 |
| 4 | `EWBCreditBridge()` | none | 0 |

Owner configuration calls after the creations (targets from the receipts):

- On #2: `setTierFloor(0, 315 ether)`, `setTierFloor(1, 22 ether)`.
- On #3: `setGuardian(newGuardian)` only if a separate guardian is used
  (otherwise the owner wallet stays guardian); `setCreditBridge(#4)` once #4 is
  configured — one-time, the bridge must point back at #3.
- On #4: `setVault(#3)`, `setOracle(#2)`, `setUsdc(0xA0b8…eB48)`,
  `setFundingAddress(funding)`, `setLtvBps(8100)`, `setMaxDeviationBps(500)`,
  `setMaxPerLockUsdc(≥ 483128840000)`, `setTermSeconds(730 days)`.

The deploy script (`script/DeployFresh.s.sol`) interleaves these; it is not
atomic. Source files: `contracts/EWBTokenBoundAccount.sol`,
`contracts/EWBFloorOracleFresh.sol`,
`contracts/EWBWhaleVaultLifecycle.sol`, `contracts/EWBCreditBridge.sol`.

## 5. The Atomic route contracts (agreed route; deploy steps not yet in the deck)

| Creation | Constructor args |
| --- | --- |
| `UsdcEscrowLeg()` | none. Then, once `AtomicErc6551Token` exists, `setBackingToken(AtomicErc6551Token)` (owner-only, one-time) — required before any release (`release` reverts `BackingTokenNotSet` until then); a release can only take USDC above the Atomic reserve (`reserveUsdc()` = the token's whole supply at 1 unit = 1 USDC, rounded up; `ReserveProtected` otherwise) |
| `AtomicErc6551Token(string,string,address)` | owner-supplied name, symbol; backingAddress = the `UsdcEscrowLeg` address |
| `SelectiveLayerPull(address,address,address,address,address,uint256,uint256)` | (AtomicErc6551Token, EWBWhaleVaultLifecycle, EWBFloorOracleFresh, bridge = `address(0)` since borrowing is deferred, UsdcEscrowLeg, maxPerCallUnits, maxPerLockUnits — owner-set) |
| `ForkUsdcGorilla(string,string,address,address,address,uint256)` | owner-supplied name, symbol; (escrow = UsdcEscrowLeg, layer = SelectiveLayerPull, atomic = AtomicErc6551Token, lockId = a confirmed lock of the vault) |
| `CircleMintSettlementGate(address,address,address,uint256)` | (settlement = `0xc82A…46cf`, layer = SelectiveLayerPull, bridge = EWBCreditBridge or `address(0)`, maxAttestationUsdc — owner-set) |

## 6. What is not known yet — must be read or decided, never invented

- Nonce (live read just before signing), gas (estimate at signing), fees
  (owner's explicit tip), ETH balance for gas (the recorded 0.000193 ETH was
  short of the 0.000558 ETH four-contract creation cost).
- Creation bytecode from `forge build` at the stated commit (the repo holds
  sources and printed hashes, not the compiled artifact; regenerate the
  hashes after the paris setting change).
- Funding address, guardian, APR / fees, agreed recovery costs, independent
  valuation evidence for the 22 and 315 ETH floors.
- Receipt addresses for every call after a creation.

## 6.1 Prerequisites before the Atomic-route creations (read from the source)

These three are enforced by constructor checks and are NOT inside a
deployment-only authorisation — a manifest that excludes them cannot deploy
the Atomic route:

1. **Escrow USDC must be non-zero before A2/A4.** `AtomicErc6551Token`'s
   constructor reverts `ZeroSupply` when `USDC.balanceOf(backingAddress)` is
   zero, and its whole supply is fixed at that read (USDC 6-dec × 1e12 =
   18-dec supply). `ForkUsdcGorilla` reverts `ZeroAmount` when
   `UsdcEscrowLeg.usdcBalance()` is zero. So a USDC transfer to the escrow
   must happen before `AtomicErc6551Token` is created, and the amount sent
   sets the Atomic token's total supply.
2. **A confirmed lock must exist before A4.** `ForkUsdcGorilla`'s constructor
   reverts `LockNotConfirmed` unless `SelectiveLayerPull.lockConfirmed(lockId)`
   is true on the layer it is given — and that read requires a bound lock on
   `EWBWhaleVaultLifecycle` (a right in 9332 / 9246 / 8949 reserved and bound
   to its ERC-6551 account holding its own native ETH, with the oracle floor
   within ±5 %). Creating and binding that lock is a lock-creation step,
   outside a deployment-only scope.
3. **All deployers must be the owner wallet.** `AtomicErc6551Token`,
   `SelectiveLayerPull`, `ForkUsdcGorilla` and `CircleMintSettlementGate`
   check `msg.sender == OWNER` in their constructors; `SelectiveLayerPull`
   also reverts unless the vault's `oracle()` equals the given oracle and the
   token's `USDC()` equals the USDC constant; `CircleMintSettlementGate`
   requires the layer to have code and the settlement address to equal
   `OWNER`.

The sign-off order (four creations → config → atomic creations) is valid only
if step 1 (escrow USDC) and step 2 (a confirmed lock) happen before A2 and
A4; neither is in a deployment-only authorisation.

## 7. Wording the sign-off should carry (Option A)

- **Default-only enforcement.** Collateral remains restricted throughout the
  agreed term. Enforcement may occur only after a recorded financing default
  (the bridge's `markDefault` after maturity, outstanding claim remaining).
  Market price movements alone are not a default. The vault accepts a default
  only from the wired bridge; the guardian cannot record one.
- **Recovery limits.** Recovery is limited to the outstanding obligation at
  the vault's oracle ETH/USD price and to the recorded lien; the claim pays
  only the owner wallet `0xc82A…46cf`; any surplus stays in the account for
  the borrower / holder.
- **Atomic USDC reserves segregated.** Escrow USDC is the Atomic token's 1:1
  reserve and is not available for unrelated debt recovery.
- **Write-off is not repayment.** Recording zero outstanding debt does not
  establish that Circle received payment.
- **Boundaries.** Aave out; L1T / L2T / L3T, CRO, PERP out; the layer token is
  non-redeemable; no Circle terms are Circle's until Circle signs; no
  independent audit exists; the full ecosystem valuation is stated, not read.

## 8. Source facts the code now enforces (for the sign-off's accuracy)

- Native ETH collateral: vault reads `account.balance`; account lien is
  `lienETH` on `address(this).balance`.
- `LOCK_TERM = 730 days`, `MAX_LOCK_TERM = 1,095 days`; the bridge caps the
  maturity at the lock's expiry (`dueAt = min(now + term, expiresAt)`).
- `recordDefault` is `onlyBridge`; `claimAccountLien` enforces recipient
  `OWNER`, value ≤ lien, value ≤ outstanding claim at the oracle price.
- `SelectiveLayerPull.MAX_TRANCHES = 3`; the lifecycle vault answers
  `lockLiquidated`; `AtomicErc6551Token` and `ForkUsdcGorilla` are 1:1
  USDC-backed at the escrow and do not themselves enforce deed liquidation.
- Escrow release (`UsdcEscrowLeg.release`) is owner-only to `OWNER`, and a
  release cannot drop the escrow below the Atomic token's reserve: after the
  one-time `setBackingToken(AtomicErc6551Token)`, `release` reverts
  `ReserveProtected` if the remaining USDC would be below `reserveUsdc()`
  (the token's `totalSupply()` at 1 unit = 1 USDC, rounded up); only the
  surplus above the reserve can leave. Before the link, a release reverts
  `BackingTokenNotSet`. The escrow reads no lock, term or bridge debt; the
  reserve is what it protects.
