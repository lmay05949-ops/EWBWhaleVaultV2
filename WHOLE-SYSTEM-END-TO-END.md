# The whole system, end to end: debt-backed by design, no debt open yet

Read-only summary, 2026-12-15. No code was deployed or called, no build or test
was run here, and every value is a read already recorded in the documents named.

## 1. One paragraph

The system is **debt-backed by design**. Its protocol is a collateral-value
framework on restricted NFT minting rights: the vault assigns tiers to token IDs
and records locks (`lockMintingRights`) with an ETH face and a USD face, the face
is a recorded value and not ETH deposited, and a credit line is drawn against it
(the bridge's `ltvBps` 3000 → 189 WETH on the 630 ETH face). The debt is the
protocol's own contract, `EWBLendPool` (a 30-day term by default and up to 365
days, no interest — the debt is repaid exactly — partial repayment, default past
`dueAt`, `seize` and `sweep`), held here as a prototype. **No debt is open
yet**: the debt is zero and the position is therefore **unencumbered** — that is
zero debt, not the absence of a protocol. Beside it stands a separate ERC-6551 ETH
ring-fence, governing ETH for its own locks. Circle is the intended USDC lender,
and no authorisation, receipt or USDC issuance is recorded.

## 2. The layers, and the state of each

| Layer | What it is | State on record |
| --- | --- | --- |
| Minting-rights vault `0x2E4C…2738D` | delegatee: locks, tiers, face | verified source; `borrowUSDC` books on `address(this)` |
| Whale vault `0x7048…07529` | lock authority, tiers, revalue, unlock | verified source; R-1 to R-6 open; `lockCount()` 0 |
| V2 `0x7B9f…9A08` | unverified clone; 2 locks, 630 ETH face | not a proxy; no verified source |
| Credit bridge `0xb414…BA57` | deploys credit as ETH for a lock | verified source; `whaleVault()` `0x2E4C…`, not the whale vault |
| Callback `0x6EF4…9D41` | pointer both `creditBridge()` and `deltaVault()` return | code exists, no verified source; the bridge is absent from it |
| Delta vault `0x173e…C12D` | yield vault | verified source; no `approveDelegation`, no borrow |
| Credit gateway `0x44839…E452` | reconstructed ABI, inferred names | unverified; gates read 0; 1 tx ever |
| Aave route | collateral → delegation → draw | collateral 0 and delegation 0 on every EWB account; no draw |
| Debt engine `EWBLendPool` | the protocol's debt contract: `TERM` 30 days, `MAX_TERM` 365 days, no interest, partial repay, default past `dueAt`, `seize` and `sweep` | **in the protocol's design**; prototype only, not deployed; findings D-6 to D-8 and F-02 open |
| ERC-6551 ring-fence `EWBRingFence6551` | ETH for its own locks, 630 ETH face | prototype; Part B findings open |
| Token-bound account `EWBTokenBoundAccount` | signer, ERC-1271, `execute` (call) | prototype; Part B findings open |
| Sign-only USDC `EWBSignOnlyUSDC` | EIP-712 delegation digest, no token-moving function | prototype; cap 10,000 USDC |
| NFT contract `0x0c06…3A4` | collection, `withdraw()` 57/40/3 and 82/15/3 | verified from its ABI; no burn, no redeem, no ETH payout |
| The website | read-only dashboard and reports | release page live; branch changes not live |

## 3. Is it debt-backed?

**Yes, by design — and no debt is open yet, so it is unencumbered.** On the
record:

- **The protocol is debt-backed**: a lock's recorded face is the collateral, a
  credit line is drawn against it at the bridge's `ltvBps` 3000, and the debt is
  the protocol's own contract `EWBLendPool`, with `dueAt`, partial repayment,
  default past `dueAt`, `seize` and `sweep`.
- **Zero debt is an open capacity, not an absent protocol**: every Aave gate reads
  zero on all three EWB accounts — collateral 0, debt 0, health factor at its
  maximum — and all six `borrowAllowance` rows read 0. Unencumbered means no debt
  has been drawn; the facility is in place in the design.
- **What is not in place is the deployment**: the debt contract is the prototype
  `EWBLendPool` only, the credit route leads to no verified contract, and the
  vault's own USDC debt, Aave position and lock state were never read on
  `0x2E4C…` — unstated, not zero (`EWB-Lock-Adapter`
  `docs/EWB-WhaleVaultV2-Audit.md`).
- A failed `onLock` is swallowed into `CreditBridgeCallFailed`, so a lock may be
  recorded with no credit.
- The 630 ETH face is a recorded value on locked minting rights: not ETH held and
  not cash collateral.

**What debt does exist is Aave's own, on no EWB account:** the market's USDC
variable debt reads 2,472,697,258.92 USDC and its WETH variable debt 1.857M
WETH, with 560,842,360.66 USDC spare in the USDC reserve. The wallet's own USDC
reads 1.324975, and no EWB account carries collateral or debt.

So the system is debt-backed by design, with no debt open and therefore
unencumbered; what it is not yet is deployed.

**Not established as usable credit.** The 30% line (189 WETH on the 630 ETH
recorded face) is a designed maximum: the verified EWB borrowing allowance is 0 in
all six recorded rows, the debt drawn is 0, and the external delegatee position
is unknown. The deployed `EWBMintingRightsVault.borrowUSDC` passes
`onBehalfOf = address(this)`, not a delegator, so a delegation to
`0x2E4C…2738D` is never consulted on that path; a delegated draw needs
`borrow(USDC, amount, 2, 0, delegator)` sent by the delegatee with the
delegator's collateral behind it. Resolve that mismatch and take the three
readings in `ONBEHALFOF-AND-CREDIT-AUDIT-FIX.md` before authorising any
borrowing allowance.

## 4. What the design still needs before a debt is drawn

1. A deployed, non-upgradeable debt contract with the terms fixed at it:
   `dueAt`, partial repayment, default past `dueAt`, `seize` and `sweep`
   (`docs/EWB-LendPool-Audit.md`, `docs/EWB-Draw-Audit-630.md` D-6, D-7). The
   prototype `EWBLendPool` charges no interest and its term is the human's,
   `MAX_TERM` 365 days; it is not deployed.
2. Collateral on the account that carries the debt, and a credit delegation from
   that account — neither exists on any EWB account. The `onBehalfOf` account is
   the one that matters: the deployed `borrowUSDC` names itself, so the draw has
   to be `borrow(USDC, amount, 2, 0, delegator)` sent by the delegatee, with the
   delegator's collateral behind it and its `approveDelegation` on the USDC
   variable debt token `0x72E9…D004` (`ONBEHALFOF-AND-CREDIT-AUDIT-FIX.md`).
3. A live credit route: a bridge whose `whaleVault()` is the vault and whose
   `onLock` is `onlyWhaleVault`, replacing `0x6EF4…9D41`, and a verified
   source for both ends.
4. Circle's authorisation as USDC lender through a verifiable on-chain
   authorisation and settlement model, not documentation alone: a verified
   recipient, the USDC debt and outstanding balance, the ETH valuation and oracle
   rules, the seizure conditions, the maximum recoverable ETH, atomic settlement
   and the treatment of surplus ETH.
5. A valuation between ETH (the collateral) and USDC (the obligation): not 1:1,
   by an explicitly defined and protected mechanism.
6. The Tier 1 to Tier 4 fixes and acceptance criteria in
   `IMPACT-ASSESSMENT-MINTING-RIGHTS-VS-RINGFENCE.md`, and the Part B fixes in
   `AUDIT-6551.md`.

## 5. What is not claimed

- Nothing here is deployed, merged, signed, approved or tested: Actions is blocked
  by billing, the fork suites record 0 executed here, and Etherscan verification
  is not claimed.
- The one recorded test run is `fork-check` job `151764617787`: 52 tests passed,
  0 failed, at block `26629394` on the public RPC (2026-12-14), on the
  `EWB-Lock-Adapter` contracts, not on the ERC-6551 contracts.
- This is a static reading of the two repositories and the documents they cite;
  it adds no new read and no figure.
