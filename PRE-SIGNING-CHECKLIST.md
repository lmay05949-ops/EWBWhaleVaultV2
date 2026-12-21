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
