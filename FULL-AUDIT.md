# Full audit — the plain-English summary checked against the code

Checked against the sources and the fork logs. Corrections are marked **✗**.

## 1. Lock-up value and what can be pulled

- Face: **315 ETH per fresh lock**, two locks, 630 ETH combined — the vault's
  recorded valuation, not ETH or WETH held. Verified on the fork:
  `faceValueETH` 315,000,000,000,000,000,000 and `faceValueUSD`
  471,151,800,000,000,000,000,000 (471,151.8 USD) at ETH/USD 1,495.72. So
  "roughly $471k" is right for the fork print and is not a live valuation.
- Pullable now: **no live USDC** — nothing is deployed or broadcast.
- Caps in `SelectiveLayerPull`: `MAX_TRANCHES = 2`, plus the constructor-set
  `maxPerCallUnits` and `maxPerLockUnits`, the holder balance, the USDC peg
  and the escrow leg. **No 81 % constant exists** in `SelectiveLayerPull`,
  `ForkUsdcGorilla`, `CircleMintSettlementGate` or `SIGNING-PACKAGE.md`. ✓
- The fork's own caps were `supply/4` and `supply/2` on a 1-unit supply — a
  test fixture, not a live cap.

## 2. The 81 % figure

No 81 % anywhere in these contracts. What exists: `MAX_TRANCHES` 2,
`MAX_DEVIATION_BPS` 500 (±5 % of the face), the 636/640 exclusion, the vault
LTV constants (EPIC 3,000 bps in the vault docs), and the recorded-only
section-6c cap 855162000. If a broker quotes 81 %, it is not from this code.

## 3. Escrow rule — one correction

- **✓** `ForkUsdcGorilla` transfers require, in order: `lockConfirmed(lockId)`
  (the vault's lock, bound, token recorded, face within ±5 % of its tier
  floor), the escrow covering the supply at 1 unit = 1 USDC, and the atomic
  token's `fullyBacked()`. A revoked attestation reads `circleSettled()` false.
- **✗ "Transfers on ForkUsdcGorilla are blocked while debt is unpaid":** the
  token never reads `EWBCreditBridge` — it has no bridge argument and no debt
  read. Non-zero `outstandingDebt(lockId)` blocks **`gatesReady`** on
  `CircleMintSettlementGate`, and it blocks `SelectiveLayerPull.pull` **only
  when a bridge address is wired** (`bridge != address(0)`); the fork run
  wired `bridge = address(0)` for the layer, so `pull` was not debt-gated
  there.
- **✓** `ForkUsdcGorilla` is non-redeemable: no `redeem`, `unwrap` or mint;
  USDC `0xA0b8…eB48` is the only redeemable asset; Circle issuance is
  off-chain and escrow-gated.

## 4. LTV and APR

- **✓** Neither is in `ForkUsdcGorilla` or `SelectiveLayerPull`.
- **✗ "LTV only becomes real in EWBCreditBridge":** LTV also exists inside
  the vault's own tier table (EPIC 3,000 bps, per the vault docs) and in the
  fork run of `EWBCreditBridge` (`setLtvBps(3000)` — owner-set, not a
  constant). No LTV is read by the layer or the token.
- **APR: no rate is recorded anywhere in these contracts.** Any APR, term or
  settlement rule is a Circle Mint / facility term — not read, not asserted.

## 5. Signing blockers — confirmed

Live RPC read of nonce 685 and the ETH balance; deployment receipt targets;
`cast sig` selectors; gas limit at fork estimate + 20 % with an explicit tip
buffer. The §C Circle `personal_sign` message is the only non-tx exception,
and still needs its Circle account id.

## 6. Gaps that remain true

- No fresh-mint / `onERC721Received` ID capture test (real owner-held IDs
  9332, 9246, 8949 are used).
- The vault refuses 636/640 before the layer does, so the layer's own
  `ExcludedTokenId` branch is unreachable on a fresh vault.
- The fork test widens the fresh oracle's `chainlinkMaxAge` to 7 days for the
  late fork block (test-only configuration; the check itself is unchanged).
- Every fork-VM create address (including
  `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC`) is a VM artifact, not a
  deployment.


---

## 7. Corrections to this audit after the later contracts

The sections above were written before the escrow leg, the layer ERC-20, the
gate and the gateway adapter existed. What changes, and what still stands:

- **The "no 81 %" line needs one qualification.** There is no 81 % constant in
  `SelectiveLayerPull`, `ForkUsdcGorilla` or `CircleMintSettlementGate` — that
  still holds. But the go-live preflight workflow and the broadcast-context
  workflow both default the bridge's LTV to `EWB_LTV_BPS = 8100`, i.e. 81 %.
  So an 81 % figure does exist in this repository, as the fresh deploy's
  bridge LTV, and it is not a safe-draw rule in the layer token.
- **Two different LTVs, not one.** The fresh vault's tier table (EPIC 3,000
  bps) and the bridge's owner-set `ltvBps` (3,000 in the fork test, 8,100 in
  the deploy workflow) are separate numbers; neither is read by
  `ForkUsdcGorilla` or `SelectiveLayerPull`.
- **The escrow rule now has three keys, not two.** `ForkUsdcGorilla` transfers
  require the USDC escrow covering the supply at 1 unit = 1 USDC, the lock
  reading confirmed, and `AtomicErc6551Token.fullyBacked()` — the atomic leg
  was added after this audit was first written. The correction in §3 still
  stands: the token reads no `EWBCreditBridge` debt.
- **A second settlement rail exists.** `SettlementGatewayAdapter` answers
  `railSettled(ref)` and `settlementRef()` for an OTC, exchange or
  private-credit rail; `CircleMintSettlementGate` is one optional gate beside
  it, so the Circle `personal_sign` message is no longer a prerequisite for
  wiring a rail.
- **Contracts added since §1–§6:** `UsdcEscrowLeg`, `CircleMintSettlementGate`,
  `ForkUsdcGorilla`, `SettlementGatewayAdapter`.
- **Fork run now:** `FreshLockForkTest` 6 passed, 0 failed, 0 skipped
  (A1 lock route, A2 cherry-pick, A3 gate, A4 non-zero debt blocks, A5 layer
  token, A6 alternate gateway); `SelectiveLayerPullForkTest` 3 passed.
- **Unchanged and still open:** no Mainnet deploy, no broadcast, no nonce-685
  signature; the gaps in §6 stand (no fresh-mint capture test, 636/640 refused
  by the vault before the layer, the test-widened Chainlink window, fork-VM
  addresses never used as targets).
