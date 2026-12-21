# Pre-signing checklist — Etherscan / Ballet cold wallet, `0xc82A…46cf`

Read status: **5 items PASS, 3 PENDING** (see each line). Nothing was signed,
broadcast or deployed; no Circle funds are claimed. Signing route: Etherscan
sign only (hellonode.net is stale). Aave stays out: E-Mode 0, section-6c cap
`855162000` to `0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D`.

## A. Fork-proof prerequisites

| # | Item | Status | Evidence |
| --- | --- | --- | --- |
| A1 | Pinned-block Mainnet fork test passes for a route that clears `lockConfirmed()` (fresh vault + fresh tiered oracle + verified account implementation, not the `0x7048…` baseline alone) | **PENDING** | No fresh vault, no fresh oracle, no fresh token exist. Only the baseline ran. |
| A2 | Cherry-pick `pull(lockId, amountUnits)` fork test passes: 2-tranche cap, USDC 6-decimal `fullyBacked()`, 636/640 exclusion | **PENDING** | Needs a confirmed (`lockBound`) lock from A1: a lock confirms only when it is bound and records a token. |
| A3 | `CircleMintSettlementGate` has its own passing fork test (read-only, attestation-gated, no implied on-chain USDC minting) | **PENDING** | The gate is a spec only (`CIRCLE-MINT-SETUP.md` §B); the contract is not written and not compiled. |
| A4 | Isolation verified: avaaa (E-Mode 0), the section-6c cap, `EWBCreditBridge`, AAVE/CRO/PERP/L1T/L2T/L3T stay outside the gate | **PASS (source read)** | Neither `SelectiveLayerPull.sol` nor `AtomicErc6551Token.sol` names Aave; the layer reads no WETH; the bridge is only read when a bridge is set (`whaleVault()`, `outstandingDebt(lockId)`), never written. No automated isolation assertion exists yet — that is A3's job. |
| A5 | Branch commits match across remotes (`ring-fence-777` pushed; no stale hellonode.net assumption) | **PASS** (was FAIL / PARTIAL at `e6a7d40`) | `git status` reads clean and up to date with `origin/ring-fence-777`; `ring-fence-777` is pushed at `9cbfa7d`, the harness branch `verify/selective-layer-fork` at `7eaddfc`. The earlier FAIL / PARTIAL was accurate when it was written (`ring-fence-777` was then at `e6a7d40`, unpushed). `hellonode.net`'s own `data.json` is still stale (block 26630146) and still shows wallet-write buttons — an off-repo page fact, which is why no hellonode page is used as a signing front end and the docs say Etherscan sign only. |
| A6 | Nothing sent to avAA (Aave): no E-Mode change, no section-6c approval, no borrow, no repay, no Aave transaction | **PASS** (by construction) | The two new contracts make no Aave call and hold no allowance; the section-6c values are recorded constants only; E-Mode stays 0. "Stop send AvAA" holds: every push here is a commit to a repo, never a chain transaction. |

## B. Decoded calldata gate

| # | Item | Status | Evidence |
| --- | --- | --- | --- |
| B1 | Target address, 4-byte selector and decoded arguments match the reviewed source/ABI byte-for-byte | **PENDING** | Targets are not deployed: the ERC-6551 implementation has no code, the fresh vault/oracle are not deployed, the gate is not written. Selectors are not yet computed (`cast sig`), and none is asserted. |
| B2 | Nonce equals 685, re-read right before signing; explicit gas limit and tip buffer (not 18 wei) | **PENDING** | Nonce 685 was read at block 26677711; it must be re-read at signing time. No gas limit or tip buffer is set yet. |
| B3 | Beneficiary/signer targets equal `0xc82A…46cf`, zero approvals to third parties, proxies or delegatecall helpers | **PASS (source read)** | `OWNER` is the same constant in `AtomicErc6551Token`, `SelectiveLayerPull`, the vault, the bridge and the router; no approve, no proxy, no delegatecall, no selfdestruct in the two new contracts. |

## C. Circle Mint address-proof signature

**Drafted, not signed; a message, not a transaction — it consumes no nonce and
changes no state.** Signing it triggers no fiat issuance and mints no USDC; it is
KYB/settlement proof only.

Sign with `personal_sign` (EIP-191) on the cold wallet, exact text. Filled by the
owner on 2026-12-21; the only remaining placeholder is the Circle account id.
Verify every line against the Circle Mint application before signing:

```
EWB Circle Mint settlement address proof
Address: 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf
Chain: 1
Purpose: bind this address to the EWB Circle Mint settlement profile
Account holder: Wayne Lee Fyffe (sole proprietor — confirm exact match on Circle Mint KYB)
Circle account id: <Circle Mint account id, once opened>
IP reference: UK00003897277 (as stated by the holder)
Issued at: 2026-12-21T09:46:00Z
This is a signed message, not a transaction. It authorizes no transfer,
no mint, no redemption and no approval, and it does not change state.
```

Signing checks, in the owner's words:

- **Sign method:** an off-chain message signature (`personal_sign` / EIP-191)
  through the Ballet cold wallet — not a state transaction, so it does not
  consume nonce 685 and does not touch the ETH balance.
- **Exact KYB alignment:** if the Circle Mint application lists the trading or
  sole-proprietor name in a format different from `Wayne Lee Fyffe`, mirror that
  exact string before signing.
- **Scope boundary:** the signed proof is for Circle Mint KYB / settlement
  verification only; it authorizes no on-chain USDC minting, no avaaa or E-Mode 0
  change, and no section-6c allowance adjustment.

| # | Item | Status |
| --- | --- | --- |
| C1 | Separate non-broadcast message explicitly binding `0xc82A…46cf` to the Circle Mint settlement profile | **DRAFTED** (above); not signed |
| C2 | Domain/purpose string, timestamp and account id legible on the Ballet prompt before signing | **PENDING** the Circle account id |
| C3 | Recorded solely as KYB/settlement proof, no claim that signing triggers fiat issuance or USDC minting | **PASS (wording)** — the message text says so |

## D. What is already proven on the fork (Cloud Build)

`SelectiveLayerPullForkTest`, 3 passed, 0 failed, 0 skipped, on Ethereum
Mainnet through the verify stage: the real verified vault `0x7048…07529` (its
oracle pointer reads `0x5a82…1bEe`, `lockCount()` 0, `tiersLocked()` true),
`USDC.balanceOf(0xc82A…46cf)` = 1,324,975 base units so supply is
1,324,975,000,000,000,000, the peg holds, `pull` is refused before a lock is
confirmed, and `pull` is owner-only. No mock. Log:
`https://ewb-lock-adapter-k43i--preview.freemilk.app/selective-layer.log`.

## E. The gate that unlocks the rest

A1 is the bottleneck: the verified vault cannot lock a fresh 315 ETH right
(`tiersLocked()` true, `lockCount()` 0, and the single-floor oracle's 4.29 ETH
floor is far outside ±5 % of 315 ETH). A route that clears needs the verified
`EWBTokenBoundAccount` implementation deployed, then a fresh
`EWBWhaleVaultFresh` + `EWBFloorOracleFresh` (floor 315 ETH, under the 500 ETH
no-TWAP cap), then `setTokenTiers` → `reserveRight` → mint → `createAccount` +
bind → `lockConfirmed` → `pull`.


---

## F. Update — the fresh route and the two-sided escrow now run on the fork

Cloud Build verify stage, Ethereum Mainnet fork (no mock, real collection,
real USDC, real WETH, canonical registry; the contracts under test deployed
from their own source by the owner's prank):

- `FreshLockForkTest` — **3 passed, 0 failed, 0 skipped** in 1.25 s
  (`https://ewb-lock-adapter-k43i--preview.freemilk.app/fresh-lock.log`):
  `testForkA1LockConfirmed`, `testForkA2CherryPickPull`,
  `testForkA3SettlementGate`.
- `SelectiveLayerPullForkTest` — **3 passed** on the deployed vault baseline
  (`/selective-layer.log`).

What the passing run proves, read in its own traces:

- **A1 PASS** — fresh `EWBFloorOracleFresh` (floor 315 ETH set by the owner,
  Chainlink feed `0x5f4e…8419` reading 1,495.72 USD), fresh
  `EWBWhaleVaultFresh`, verified `EWBTokenBoundAccount`; `setTokenTiers` →
  `reserveRight` → real registry `createAccount` → the account's own WETH
  deposit → `bindRight`; `lockConfirmed(lockId)` true, `lockBound` true,
  `isMintingRightLocked(9332)` true.
- **A2 PASS** — two slices pulled to `0xc82A…46cf` (tranche count 1, then 2),
  a third tranche refused, and with leg B emptied
  (`UsdcEscrowLeg.release(usdcBalance)`) `usdcEscrowCovered()` false and the
  pull refused with nothing moved.
- **A3 PASS** — `CircleMintSettlementGate`: no attestation → not settled; an
  above-cap attestation refused (`AboveCap(2e9, 1e9)`) and nothing recorded;
  the owner's attestation recorded, `circleSettled()` true; a non-owner
  `revokeAttestation()` refused; `gatesReady(lockId)` equals
  `lockConfirmed(lockId)`.
- Two-sided escrow: leg B is `UsdcEscrowLeg`, and it is the atomic token's
  backing address, so the 1:1 USDC backing sits in the escrow (supply read
  1 unit from the escrow's own USDC read of 1).

Commits: `EWBWhaleVaultV2` `ring-fence-777` head `1933b4a`; harness
`verify/selective-layer-fork` head `371f6f4`; both pushed.

Still open before any signature: the decoded calldata gate (targets are not
deployed on Mainnet, selectors not computed, nonce 685 to re-read, gas limit
and tip buffer to set), and the Circle account id in the address-proof
message. Nothing signed, broadcast or deployed.


---

## G. The four C2 items, returned (fork only, no signature)

Cloud Build verify stage, Ethereum Mainnet fork. No Etherscan/Ballet signature
on `0xc82A…46cf`, no broadcast, no deployment, no Aave-side call.

### 1. Fresh lock + TBA fork run — PASS (3 of 3 tests in the suite)

`FreshLockForkTest`, 3 passed, 0 failed, 0 skipped, 1.25 s
(`/fresh-lock.log`): `testForkA1LockConfirmed` (gas 7,954,717),
`testForkA2CherryPickPull` (gas 9,272,275), `testForkA3SettlementGate`
(gas 8,153,973). Baseline suite `SelectiveLayerPullForkTest`, 3 passed
(`/selective-layer.log`).

Route proven in the trace: `EWBFloorOracleFresh` (feed `0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419`,
answer 1,495.72 USD, floor 315 ETH set by the owner) → `EWBWhaleVaultFresh`
→ `setTokenTiers([9332],[0])` → `reserveRight(0, "right-backed lock for USDC
drawdown", 0)` → registry `createAccount(impl, 0, 1, 0x0c06…e3A4, 9332)` →
account's own `deposit{value: 315 ether}()` → `bindRight(1, 9332)` →
`lockConfirmed(1)` true, `lockBound(1)` true, `isMintingRightLocked(9332)`
true.

**Flag — fork-VM address collision, do not read it as a deployment:** in the
fork VM the `AtomicErc6551Token` was created at
`0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC` — the *same address* recorded
for the ERC-6551 implementation. That is the test contract's CREATE address
at its nonce, not a claim that the implementation exists; the recorded
implementation still has no code on Mainnet.

### 2. Cherry-pick `pull()` fork log — PASS, with two gaps stated

- Tranche 1 pulled to `0xc82A…46cf` (tranche count 1), tranche 2 pulled
  (count 2), both amounts in slice units (1 unit = 1 USDC, 6-decimal USDC
  required, `fullyBacked()` true); `pulledUnits` per lock kept apart; a third
  lock refused (expectRevert, tranche count stays 2, `pulledUnits` 0, owner
  balance unchanged); leg B emptied via `UsdcEscrowLeg.release(usdcBalance)`
  → `usdcEscrowCovered()` false and the pull refused with nothing moved.
- **Gap 1 — no mint in the fork test.** The run uses real, already-minted
  owner-held token IDs (9332, 9246, 8949), not a fresh mint; the collection's
  `onERC721Received` ID capture is therefore not exercised here (a fresh mint
  needs the owner's merkle proof).
- **Gap 2 — 636/640 exclusion is enforced by the vault, not by the layer.**
  `setTokenTiers`/`bindRight` revert `ExcludedTokenId` for 636 and 640, so a
  fresh vault can never record a lock on them; `SelectiveLayerPull`'s own
  `ExcludedTokenId` branch is unreachable in this route (it is reachable only
  on a vault that records 636/640, e.g. the clone).

### 3. `CircleMintSettlementGate` fork log — PASS, with three gaps stated

`settledUsdc()` read 1,324,974 base units, equal to `USDC.balanceOf(0xc82A…46cf)`
at that block; `circleSettled()` false with no attestation; `gatesReady(0)`
false; `recordAttestation` above the cap reverted `AboveCap(2e9, 1e9)` with
`attestationCount` staying 0; the owner's attestation recorded → count 1,
`circleSettled()` true; non-owner `revokeAttestation()` reverted and the
count stayed 1; `gatesReady(lockId)` equalled `lockConfirmed(lockId)`.

- **Gap 3 — a stale/revoked attestation reading false is not tested**, and
  **non-zero `outstandingDebt` blocking release is not tested** (no bridge was
  wired in the fork run — `bridge` was `address(0)`), and the isolation
  assertions (no E-Mode change, no section-6c allowance, no bridge debt, no
  layer-token reads) are not yet automated in a test.

### 4. Signing package — what can be fixed now, what must be read first

Determined and stable:

| Item | Value |
| --- | --- |
| Chain | 1 (Ethereum Mainnet) |
| Owner / signer / beneficiary | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| USDC | `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48` (decimals 6) |
| WETH | `0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2` |
| Collection | `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4` |
| ERC-6551 registry | `0x000000006551c19487814612e58FE06813775758` |
| Verified vault (today, tiers locked) | `0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529` |
| Fixture oracle (current) | `0x5a82a37899219f58cBd21D7F1873554eb5A21bEe` |
| Chainlink ETH/USD feed | `0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419` |
| Gas observed on the fork (no tip buffer) | `setTokenTiers` 26,135; `reserveRight` 223,687; `createAccount` 72,721; `account.execute` (WETH deposit) 81,082; `bindRight` 135,365; `pull` 159,129; `recordAttestation` 44,242 |
| Nonce | 685 as last read (block 26677711) — **must be re-read right before signing** |

Still to read before a signature is possible (no value is invented here):

1. **Deployment addresses** for a fresh vault route (they do not exist yet, so
   no decoded call to a Mainnet target can be signed) — and, if the clone
   route is chosen, its unverified source must stay labelled.
2. **Selectors**: computed at signing time (`cast sig`), not written down now.
3. **Gas limit**: proposed as the fork estimate + 20 %, plus an explicit tip
   buffer stated in the prompt — not a default, never the 18 wei default.
4. **Nonce**: a fresh read immediately before the prompt; any owner
   transaction moves it and re-derives the predicted implementation.

Nothing signed, broadcast or deployed.


## H. Coins-tab target (dev instruction)

- **Settled funds land in the existing USDC row** on the wallet
  `0xc82A…46cf` — the Mainnet USDC ERC-20
  `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48`. No new ERC-20 economy token
  is proposed for the Coins tab: `AtomicErc6551Token` stays scoped to the
  ERC-6551 route only, and would need an explicit scope, a fork run and owner
  approval before it is treated as an economy token.
- **Legacy rows stay outside** `SelectiveLayerPull`, `AtomicErc6551Token` and
  `CircleMintSettlementGate`: L1T / L2T / L3T, AAVE, CRO, PERP,
  `EWBCreditBridge`, and the Aave-side terms (E-Mode 0, the 855162000
  section-6c cap to `0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D`).
- **Hold:** no Mainnet deploy, broadcast or Etherscan/Ballet signature until
  the C2 fork proofs pass review.
- **Open gap (unchanged):** the gate's non-zero `outstandingDebt` refusal is
  still untested — the fork run wired `bridge = address(0)`, so no bridge debt
  was read. Closing it needs a configured, financed `EWBCreditBridge` on the
  fork. The stale-attestation read (`circleSettled() == false` after revoke)
  is now asserted in `testForkA3SettlementGate`.


## I. The credit line sits in the USDC layer, Layer 3 (L3T), backed by the lock

As the owner states it, recorded and not read:

- **Denomination and layer:** the credit line is a **USDC** line in the
  **Layer 3** row — L3T `0x779fbf05fe5Cdef3F8E8edcA320d218B17e08c3d` (wallet
  row 9,999.95 L3T) beside the existing USDC row `0xA0b8…eB48` on
  `0xc82A…46cf`. Settled funds still land in that USDC row only; no new
  ERC-20 economy token is added.
- **Backed by the lock:** the collateral for the line is the confirmed
  right-backed lock — each fresh token locked at 315 ETH inside its own
  ERC-6551 account (`lockConfirmed(lockId)` true, oracle within ±5 % of the
  face), with the USDC escrow leg (`UsdcEscrowLeg`) holding the 1:1 USDC
  backing read by `SelectiveLayerPull.pull`.
- **Stays outside:** L1T / L2T rows, AAVE, CRO, PERP, `EWBCreditBridge` debt
  and the Aave-side terms are not part of the line's layer or its backing;
  the line's own gate is `CircleMintSettlementGate`, which reads
  `lockConfirmed`, `settledUsdc()` and `outstandingDebt(lockId)` only.
- Nothing here is a claim of Circle funding: the line is a facility, and no
  USDC is treated as received until a transfer from Circle is read on-chain.


## J. Owner override — Fork USDC Gorilla is a dedicated layer ERC-20

**This section supersedes §H's "no new ERC-20 economy token" line.** §H is
flipped by the owner's instruction: a dedicated ERC-20 layer token —
**Fork USDC Gorilla** — is wanted in the Ballet Coins tab, backed by the
confirmed lock and the USDC escrow. Written, not compiled, not deployed, not
signed.

- **What it is:** `ForkUsdcGorilla.sol` (in `contracts/`), modeled on
  `AtomicErc6551Token`: one fixed supply minted once in the constructor to
  `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`; owner-supplied `name` and
  `symbol`; `decimals()` 18; standard `totalSupply`, `balanceOf`, `allowance`,
  `transfer`, `transferFrom`, `approve`; no owner, no mint, no burn, no proxy,
  no delegatecall, no selfdestruct, no setter.
- **Backing rule (two-sided):** a transfer reverts unless the USDC escrow
  (`UsdcEscrowLeg.usdcBalance() * 1e12`) covers the whole supply **and**
  `SelectiveLayerPull.lockConfirmed(lockId)` reads true for its immutable
  lock; `backingUnits()` and `fullyBacked()` are live reads; a failed read
  reverts, never zero. 636/640 stay excluded upstream by the vault.
- **It is the layer representation, not the dollar:** real USDC
  `0xA0b8…eB48` remains the only redeemable asset; this token redeems
  nothing and no redemption path is wired.
- **Own address only:** it is deployed from its own source; the fork-VM
  collision `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC` is never read as
  its Mainnet address.
- **Ballet caveat:** the Coins tab shows it cleanly only as an immutable,
  verified Mainnet ERC-20 with `name()`, `symbol()`, `decimals()` and
  `balanceOf()`; price or GBP display is not guaranteed until indexers pick
  it up.
- **Still outside (§I stands):** L1T / L2T / L3T rows, AAVE, CRO, PERP,
  `EWBCreditBridge`, and the Aave-side terms (E-Mode 0, the 855162000
  section-6c cap to `0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D`).
- **Still to do before any signature:** add `ForkUsdcGorilla` to the fork
  test suite (deploy after the lock confirms, assert the supply read from the
  escrow, the refused transfer when the escrow empties, and the refused
  transfer when the lock stops reading confirmed), run it on Cloud Build,
  then return the target address, `cast sig` selectors, decoded calldata, gas
  with an explicit tip buffer, and a fresh nonce 685 read. Zero Mainnet
  deploys, broadcasts or signatures until then; the off-chain Circle
  address-proof message (§C) remains the only standalone exception.


## K. The wallet row: "Atomic Backed USDC"

As the owner names it: the layer token shows in the wallet as **Atomic Backed
USDC** — the atomic-backed USDC layer in the Coins tab. `name_` and `symbol_`
are constructor arguments (owner-supplied), so this fixes the name only; the
ticker is the owner's to choose and none is invented here. Nothing about the
contract changes: still a non-redeemable layer token, transfers gated by the
USDC escrow covering the supply and by `lockConfirmed(lockId)`.


## L. Ring-fenced from the escrows; the Circle Mint credit is issued on the escrow

As the owner states it, recorded:

- **Ring-fenced from the owner's escrows:** `ForkUsdcGorilla` and
  `CircleMintSettlementGate` read only three legs — the USDC escrow
  (`UsdcEscrowLeg`), the lock through `SelectiveLayerPull.lockConfirmed`, and
  the atomic token through `AtomicErc6551Token.fullyBacked()`. No other escrow
  of the owner is read, and none is written.
- **Lock the minting rights:** the lock is the vault's own
  `lockMintingRights` record (315 ETH per fresh right, each inside its own
  ERC-6551 account, 636/640 excluded by the vault).
- **Liquidation rules back:** the vault's liquidation path (`liquidateLock`,
  a lock past its term or one the credit bridge records debt on) sits behind
  the lock; the layer reads `lockLiquidated(lockId)` so a liquidated lock no
  longer confirms.
- **The Circle Mint credit is issued on the USDC smart-contract escrow:**
  the credit line is issued against the USDC escrow contract, not against a
  wallet balance or an off-chain promise; the escrow's live USDC read is what
  the layer and the token read before anything moves.

Fork run after these changes: **5 passed, 0 failed, 0 skipped**
(`FreshLockForkTest`, 1.62 s) — A1 lock route, A2 cherry-pick, A3 gate,
A4 non-zero debt blocks, A5 layer token (supply from the escrow, escrow-short
refusal, lock-unconfirmed refusal, atomic-backed refusal).
Commits: `ring-fence-777` `e3c2fef`, harness `adb97f2`; both pushed.
Still nothing signed, broadcast or deployed.
