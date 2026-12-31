# Route One drawdown loop — the process, pinned so it is not forgotten

Status: **HOLD — nothing signed, deployed or broadcast.** Last chain check:
block 26,723,527, Ballet nonce 702 (no pending), zero code at every predicted
vault address, oracle floor still 4.29 ETH (stale), WETH balance 0 at Ballet
and at every known EWB contract.

Follow this loop in order every time. Each step is one transaction; do not skip
ahead, and re-read the chain before the next step (nonce, code, floor freshness,
WETH balances, allowance, delegation).

## The loop (tick each step, record the tx hash)

- [ ] **0. Provider address fixed and funded.** Name the public address that
  will hold the 20 WETH. The wrapper revision of this commit allows Ballet
  `0xc82A…46cf` as provider (the earlier constructor rejected it); it must not
  be zero or the wrapper. It needs ≥ 20 WETH and ETH for gas, and it controls
  `approve` + `authorizeFunding`. *At block 26,723,573 WETH is 0 at Ballet and
  at every known EWB contract/pool — the 20 WETH must be funded before step 6.*
- [ ] **1. Oracle floor.** Ballet calls `EWBGorillaOracle 0x5a82…1bEe`
  `setManualFloor(315e18)`; keep `ewbPool` unset. Fresh only 604,800 s — if the
  loop takes longer than 7 days, repeat this before step 4 and before step 8.
  The 50 ETH no-TWAP cap applies only after `executePool()`; do not call it.
- [ ] **2. Deploy fresh WhaleVault.** Ballet sends creation data =
  `creation.hex` (artifact `fresh-whale-vault-build`) + constructor word
  `0x0000000000000000000000005a82a37899219f58cbd21d7f1873554eb5a21bee`.
  Record the receipt `contractAddress` as `V` and read `extcodehash(V)`.
  *(Predicted 0x3372…7EC3 only if this is nonce 702; `setManualFloor` at 702
  moves it to 0x633d…d88F at 703.)*
- [ ] **3. Tier the rights.** Ballet calls `V.setTokenTiers([761,871],[0,0])`
  (Epic tier 0; the verified vault starts with `tiersLocked` false).
- [ ] **4. Lock the rights.** Ballet calls
  `V.lockMintingRights([761,871], purpose, lockExpiry)` with
  `lockExpiry ≈ now + 790 days` (must cover the deed term plus margin) and
  `purpose = "EWB Deed Security Pledge | deed=0x<deedHash> | evidence=0x<evidenceHash>"`
  so the deed commitment is visible on Etherscan. Result: lock ID 1, face
  630 ETH. Record the lock ID.
- [ ] **5. Deploy the Route One wrapper.** Creation bytecode from the
  `route-one-unsigned-build` artifact, constructor
  `(V, wethProvider, extcodehash(V), nftHash_ = 0xacb480097f75fa7290e6eef4227fa551055523d36b968ae5a62a5b844e02fae0)`.
  Record `W`.
- [ ] **6. Provider consent and WETH.**
  `WETH 0xC02a…6Cc2 approve(W, 20e18)` then
  `W.authorizeFunding(agreementDigest([deedHash, evidenceHash, termsHash, 1,
  deedExpiry, deadline]), 20e18)` from `wethProvider`.
- [ ] **7. Credit delegation.** Ballet calls
  `approveDelegation(W, 10000000000)` on the USDC variable debt token
  `0x72E9…D004` — exactly 10,000 USDC (the wrapper requires the allowance to
  equal the tranche and it is consumed to zero).
- [ ] **8. The drawdown — one Ballet transaction.**
  `W.bindAndDrawAsBallet((deedHash, evidenceHash, termsHash, 1, deedExpiry, deadline))`
  — pulls 20 WETH from the provider, supplies to Aave `onBehalfOf = Ballet`,
  checks oracle/lock/delegation/HF ≥ 2.0, borrows 10,000 USDC on Ballet and
  forwards it to Ballet atomically.
- [ ] **9. Verify the result.** Ballet USDC +10,000; USDC variable debt on Ballet
  = 10,000; aWETH on Ballet ≈ 20; HF ≈ 2.70 at $1,604.67 ETH; wrapper
  `cumulativeDrawn` 10,000 and `remainingFacility` 0; record every tx hash.
- [ ] **10. Repay (separate, later).** Ballet approves USDC to Aave Pool
  0x8787…A4E2 and calls `repay(USDC, owed, 2, 0xc82A…46cf)` with `owed` = live
  variable debt balance (principal + interest). No release function exists in
  the wrapper; transfer of aWETH or early unlock is Ballet's own decision.

## Facts that must never be forgotten

1. Whale V1 `0x7048…07529` cannot tier or lock 761/871 (`tiersLocked` true);
   the fresh vault is the one used. No clone.
2. The deed collateral is the unminted rights 761/871, 630 ETH **designated**
   face — not WETH and not Aave collateral.
3. Aave collateral is the 20 WETH, supplied for Ballet; ~20 aWETH then belongs
   to Ballet's Aave account. Liquidation is Aave's over that collateral.
4. 20 WETH was chosen deliberately (HF ≈ 2.70, tolerates ~26% ETH drop);
   the bare minimum was 14.83 WETH for HF 2.0.
5. The wrapper is single-shot 10,000 USDC (`FACILITY_CAP = 10_000e6`).
6. `bindAndDrawAsBallet` is the only "one signature" step; seven setup
   transactions come before it, each signed by Ballet or the provider.
7. The legal deed must be signed and its `keccak256` hashes used in step 4/6/8;
   the vault's unlock is owner-only with no expiry or debt check, so the deed's
   covenants (no early unlock or revalue, default remedies) are contractual.
8. Nothing is signed by this repo, and Ballet `0xc82A…46cf` is the sole signer
   for its transactions.
9. The wrapper asserts the Aave provider `0x2f39…4E9e`, E-Mode 0 for the
   provider, USDC reserve active/not frozen/not paused/borrowing-enabled,
   `borrowAllowance(Ballet, wrapper) == 10,000,000,000` exactly, and the
   Section 6c cap `borrowAllowance(Ballet, 0x2E4C…2738D) <= 855162000`.
   Ballet's current 10,000,000,000 allowance to `0x2E4C…` must be reduced
   first (`approveDelegation(0x2E4C…2738D, 855162000)`), or draw reverts
   `Section6cCapExceeded`.
