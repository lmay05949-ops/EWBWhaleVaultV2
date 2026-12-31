# Route One drawdown loop — the process, pinned so it is not forgotten

Status: **HOLD — nothing signed, deployed or broadcast.** Last chain check:
block 26,751,608, Ballet nonce 716 (untouched), WETH balance 0 at Ballet, ETH
0.014300 at Ballet, `borrowAllowance(Ballet, 0x2E4C…2738D)` still
10,000,000,000 and `borrowAllowance(Ballet, Ballet)` 10,000,000,000, zero code at
`0x7087…8eD3` (what a creation at nonce 716 would have been) and at every
predicted address. Oracle
floor still stale until step 1 runs.

Wrapper artifact SHA-256 (job log of run 53004196038, commit `15c9f19`; the
contract sources are identical to `8bbca93`, only the workflow gained a `cat`
line):

```
bc5cf7e5d0ef6f947f2eda5d63db3d3920e5d9235bf99d20407526ad8a6ffef6  wrapper-creation.hex
651387b23f26f5614589e3aed917153662c12d7120c995cf4a965192f1ee33c0  wrapper-runtime-template.hex
4b6d31d77365522e12ad1ece342a1097092e14ad3158d4db99ecfa424703662d  standard-json-input.json
```

Predicted create addresses if the ten transactions go exactly in the order
below with no other Ballet transaction in between: vault `V` at nonce 718 =
`0x12ef80959BcA4E9144f4cb8d526ccf3FdcbB21bB`, wrapper `W` at nonce 721 =
`0xECfD39F61aE238d586E59f19471244877A6fdcbc`. Confirm both from the receipts;
any extra transaction shifts every later one.

Follow this loop in order every time. Each step is one transaction; do not skip
ahead, and re-read the chain before the next step (nonce, code, floor freshness,
WETH balances, allowance, delegation).

## The loop (tick each step, record the tx hash)

- [ ] **0. Provider address fixed and funded.** Name the public address that
  will hold the 20 WETH. The wrapper revision of this commit allows Ballet
  `0xc82A…46cf` as provider (the earlier constructor rejected it); it must not
  be zero or the wrapper. It needs ≥ 20 WETH and ETH for gas, and it controls
  `approve` + `authorizeFunding`. *At block 26,751,608 WETH is 0 at Ballet (ETH
  0.014300) — the 20 WETH and gas headroom must be funded before step 6.*
- [ ] **0b. Section 6c allowance — Ballet, first transaction (nonce 716).**
  Ballet calls `approveDelegation(0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D,
  855162000)` on the USDC variable debt token `0x72E9…D004`; the allowance reads
  10,000,000,000 at block 26,751,608 and the wrapper reverts
  `Section6cCapExceeded` while it is above 855,162,000. Do this before step 8;
  putting it first keeps the nonce predictions below exact.
- [ ] **1. Oracle floor.** Ballet calls `EWBGorillaOracle 0x5a82…1bEe`
  `setManualFloor(315e18)`; keep `ewbPool` unset. Fresh only 604,800 s — if the
  loop takes longer than 7 days, repeat this before step 4 and before step 8.
  The 50 ETH no-TWAP cap applies only after `executePool()`; do not call it.
- [ ] **2. Deploy fresh WhaleVault.** Ballet sends creation data =
  `creation.hex` (artifact `fresh-whale-vault-build`) + constructor word
  `0x0000000000000000000000005a82a37899219f58cbd21d7f1873554eb5a21bee`.
  Record the receipt `contractAddress` as `V` and read `extcodehash(V)`.
  *(Predicted `0x12ef…21bB` only if this is nonce 718 — step 0b at 716 and
  `setManualFloor` at 717 move it there; otherwise trust the receipt.)*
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
  Creation sha256 `bc5cf7e5…fef6` (above). Predicted `0xECfD…dcbc` at nonce 721.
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
  = 10,000; aWETH on Ballet ≈ 20; HF ≈ 2.66 at $1,584.77 ETH (block 26,751,710); wrapper
  `cumulativeDrawn` 10,000 and `remainingFacility` 0; record every tx hash.
- [ ] **10. Repay (separate, later).** Ballet approves USDC to Aave Pool
  0x8787…A4E2 and calls `repay(USDC, owed, 2, 0xc82A…46cf)` with `owed` = live
  variable debt balance (principal + interest). No release function exists in
  the wrapper; transfer of aWETH or early unlock is Ballet's own decision.

## After mining — read-backs

1. `extcodehash(V)` is the `whaleHash_` passed to the wrapper constructor.
   `extcodehash(W)` is `keccak256` of the wrapper's deployed runtime bytes.
   The sha256 in `wrapper-hashes.txt` is over the hex **text** file, so compare
   it by hashing the same file, and compare the chain value with
   `keccak256("0x…runtime-template…")` (`ethers.keccak256(runtimeHex)`), never
   the sha256 against the extcodehash.
2. Ballet: USDC +10,000; aWETH ≈ 20; `balanceOf(Ballet)` on `0x72E9…D004` =
   10,000 USDC; wrapper `cumulativeDrawn` 10,000, `remainingFacility` 0,
   `drawn` true, HF ≈ 2.66. `borrowAllowance(Ballet, W)` is consumed to 0.
3. Verify both contracts — the licences differ, so check each on its own:
   - Vault `V`: Etherscan → Verify & Publish → Solidity (Standard-Json-Input),
     paste `standard-json-input.json` from the `fresh-whale-vault-build`
     artifact (compiler `v0.8.19+commit.7dd6d404`, optimizer 200, viaIR true,
     evmVersion paris, **GPL-3.0**), constructor argument
     `0x0000000000000000000000005a82a37899219f58cbd21d7f1873554eb5a21bee`,
     as in `EWB-Fresh-WhaleVault-Deploy.md`.
   - Wrapper `W`: same flow with `standard-json-input.json` from the
     `route-one-unsigned-build` artifact (sha256 `4b6d31d7…662d`), **MIT**.
     Constructor argument is ABI-encoded
     `(address V, address 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf,
     bytes32 extcodehash(V), bytes32 0xacb480097f75fa7290e6eef4227fa551055523d36b968ae5a62a5b844e02fae0)`
     — four 32-byte words: `0x` + padded `V` + padded Ballet + the vault's
     `extcodehash` + the `acb480…fae0` word.
   - Or Sourcify with no web form: `forge verify-contract --verifier sourcify
     --chain 1 <address> <Contract> --constructor-args <abi-encoded hex>`
     (vault `EWBWhaleVault`, wrapper `EWBRouteOneFundingWrapper`).

## Facts that must never be forgotten

1. Whale V1 `0x7048…07529` cannot tier or lock 761/871 (`tiersLocked` true);
   the fresh vault is the one used. No clone.
2. The deed collateral is the unminted rights 761/871, 630 ETH **designated**
   face — not WETH and not Aave collateral.
3. Aave collateral is the 20 WETH, supplied for Ballet; ~20 aWETH then belongs
   to Ballet's Aave account. Liquidation is Aave's over that collateral.
4. 20 WETH was chosen deliberately (HF ≈ 2.66 at block 26,751,710: WETH
   $1,584.77, USDC $0.99976, liquidation threshold 84%). HF 2.0 holds until ETH
   is $1,190.20, a 24.9% fall; the bare minimum at that block was ~15.02 WETH.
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
