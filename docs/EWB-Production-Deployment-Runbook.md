# EWB Deed-Only Production Deployment Runbook

Status: production-ready package for the deed-only 15-step sequence on Ethereum Mainnet (chain ID 1).
Certificate baseline: commit `526b58b` (branch `fix/erc6551-activation-gate`).
Financial HOLD active: `DEPLOYMENT_AUTHORIZED=false`, `SIGNING_AUTHORIZED=false`, `BROADCAST_AUTHORIZED=false`, `BORROWING_AUTHORIZED=false`, `AUTHORIZED_BORROWING_WETH=0` until the owner authorizes and signs. Nothing here signs or broadcasts.

Artifacts: `deploy/deed-only-deployment-manifest.json`, `deploy/deed-only-unsigned-txs.json`, `deploy/deed-runtime-hashes.json`, `deploy/creation-bytecode/*.hex`, `scripts/verify-deed-hashes.py`, `scripts/check-reproducible-build.py` (CI runs it before recording hashes), `scripts/build-lock-deed-calldata.py`.

## Preconditions (check before signing)

1. Sender and controller: Ballet `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`.
2. Re-read Ballet pending nonce. It must be **715**; otherwise regenerate every predicted address and calldata (manifest `predictedAtNonce715` is only valid at 715).
3. Confirm token IDs **761** (`0x2f9`) and **871** (`0x367`) are unminted: `ownerOf(761)` and `ownerOf(871)` revert with `ERC721: owner query for nonexistent token` on collection `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4`. If either is minted, stop — `bindLock` will revert.
4. Confirm all five predicted addresses have 0 code and 0 ETH (`implementation 0xcDB004aE…c7f`, `vault 0x70878369…eD3`, `authority 0xA4a8080A…fd85`, accounts `0x108d7859…60e3` / `0xc05eb2a3…9c8e`).
5. Confirm the certificate hashes match `deploy/deed-runtime-hashes.json` at the reviewed commit (`python3 scripts/verify-deed-hashes.py`).
6. Do not set any facility recorder; this is the deed-only deployment, and zero-debt release at maturity works only while `recorder == address(0)`.

## The 15 transactions (all from Ballet, value 0)

Use `deploy/deed-only-unsigned-txs.json`: steps 1–3 carry the full creation calldata (bytecode + ABI-encoded constructor arguments); steps 4–11 and 13–15 carry exact calldata; step 12 is built at signing.

| Step | Call | Target / data |
| --- | --- | --- |
| 1 | CREATE `EWBUnmintedDeedAccount()` | `data` from tx file → impl `0xcDB004aE…c7f` |
| 2 | CREATE `EWBUnmintedRightsVault(oracle 0x5a82…1bEe)` | `data` from tx file → vault `0x70878369…eD3` |
| 3 | CREATE `EWBMintingRightsAuthority(impl, vault)` | `data` from tx file → authority `0xA4a8080A…fd85` |
| 4 | Registry `createAccount(impl, 0, 1, collection, 761)` | tx file → account #761 `0x108d7859…60e3` |
| 5 | Registry `createAccount(impl, 0, 1, collection, 871)` | tx file → account #871 `0xc05eb2a3…9c8e` |
| 6 | Authority `setImplementationApproval(impl, true)` | tx file |
| 7 | Authority `setAuthority(761)` | tx file |
| 8 | Authority `setAuthority(871)` | tx file |
| 9 | Account 761 `configureDeedRole(authority, Ballet)` | tx file |
| 10 | Account 871 `configureDeedRole(authority, Ballet)` | tx file |
| 11 | Vault `setDeedAuthority(authority)` | tx file |
| 12 | Vault `lockDeedRights([761,871], purpose, expiresAt)` | `python3 scripts/build-lock-deed-calldata.py <expiresAt>`; `expiresAt = signing block timestamp + 63,072,000 + small margin`; returns lockId 1 |
| 13 | Authority `approveDeedByController(deedId, 761)` | tx file (deedId `0x0f33fe08…24af`) |
| 14 | Authority `approveDeedByController(deedId, 871)` | tx file |
| 15 | Authority `bindLock(1, deedId)` | tx file |

Order matters: step 12 (vault lock) precedes steps 13–14 (controller approvals) and step 15 (bind).

## Readback after step 15

- `authority.enforced(block.timestamp) == true`, `authority.locked() == true`, `authority.recorder() == address(0)`.
- `authority.deedHash() == 0x0f33fe0857a45ce51343d69f5d8e7f91cf598bf3218722ff56fd2f2937eb24af`; `authority.deedValueEth() == 630 ether`; `authority.expiresAt() == vault.getLock(1).expiresAt`; `authority.oracleFloorEth() > 0` (this is the oracle floor, e.g. 4.29 ETH — not the 315 ETH declared face).
- `vault.getLock(1)` → tokenIds [761, 871], face 630 ETH, active true.
- `authority.deedStatus(761)` and `deedStatus(871)`: bound true, lockActive true, dualApproved true, certified false.
- Both bound accounts report `deedAuthority() == authority` and `deedSigner() == Ballet`.

## Post-deployment production certification (M-02)

1. Verify deployed runtime equals the certificate:
   - `EWBUnmintedDeedAccount` has no immutables: deployed runtime must equal `deploy/runtime-bytecode/EWBUnmintedDeedAccount.hex` byte for byte; lowercase `0x`-hex text SHA-256 must be `d1f94fcdab6d0ca611eba0b4c38d553f4b2f851df5798d7fc683a4aa6e4a7d45`.
   - Vault and authority: zero the `immutableReferences` ranges from `deploy/deed-runtime-hashes.json` before comparing with the template runtime SHA-256 (`86a63881…fa1c` / `a8abbc4a…3ffd`).
2. Update the activation verifier certificate to this implementation: `CERTIFIED_RUNTIME_SHA256` in `scripts/verify-activation-runtime.py` and `scripts/erc6551-activation-review.py`, the constant in `test/PR31ActivationForkGate.t.sol`, and re-pin the block/header to a block at or after the deployment block using an independently sourced hash (e.g. Blockscout).
3. Set repository variables only with verified values: `APPROVED_ACTIVATION_IMPLEMENTATION` = deployed implementation address; `APPROVED_ACTIVATION_SHA` = reviewed HEAD SHA (required when `ACTIVATION_CERTIFICATION_MODE=production`); `LIVE_*` variables only after the financing setup is deployed and verified.
4. Re-run `erc6551-activation-gate-ci`.

## Release at maturity (no recorder)

After 730 days with zero WETH debt, Ballet calls `authority.release()`; it succeeds while `recorder == address(0)` and `drawnWeth == 0`. Then Ballet calls `vault.unlockDeedRights(1)`. A recorder configured before maturity makes release require a readable zero `outstandingByLock(whaleLockId)`; `replaceRecorder()` is allowed only while `drawnWeth == 0` and no provider WETH debt exists.

## WETH facility payload (optional leverage loop)

Separate unsigned payload: `deploy/weth-facility-unsigned-txs.json`, built by `scripts/build-weth-facility-payload.mjs` and committed by the `deed-hashes` workflow. It extends the 15 deed steps with:

- step 16: `CREATE EWBAaveDrawdownBridge(provider, implementation, authority)` at nonce 730, predicted bridge `0x0cce6d43fef7b3b6b686a09f4e497852c617fbce`, creation bytecode in `deploy/creation-bytecode/EWBAaveDrawdownBridge.hex` (SHA-256 `d157ae16e7ccc3dfc5b72b659d6f7d697ef5d813bcd3493e7fc9ffde389cc792`), settlement constant Ballet;
- step 17: `authority.setRecorder(bridge)` (requires provider WETH variable debt 0);
- step 18: bounded `WETH.approve(Pool, initialCollateral + 20 WETH)`;
- step 19: `Pool.supply(WETH, 35 WETH, Ballet, 0)` (initial equity);
- step 20: `WETH_DEBT.approveDelegation(bridge, 20 WETH)`;
- steps 21–28: four 5 WETH tranches of `bridge.drawWETH(5 WETH)` then `Pool.supply(WETH, 5 WETH, Ballet, 0)`. The bridge enforces HF >= 2.0 before and after each draw, delegation, collateral and the 20 WETH cap; projected HFs after each draw are 5.88, 3.36, 2.52 and 2.10, final 2.31 at the 84% liquidation threshold. `authorizedBorrowingWeth` stays 0 until the owner authorizes signing.
- Repay loop: send WETH to the bridge, then `repayWETH(amountWeth)`; release stays gated until expiry and zero debt.
- The 500,000 USDC direct Aave borrow (`selector 0xa415bcad`, template in `separateUsdcBorrowTemplate`) is NOT part of this nonce sequence and must not be broadcast with it.

Provider defaults to Ballet (`PROVIDER` overridable); re-read the pending nonce before signing any step.

## Separate 100,000 USDC Aave drawdown payload

`deploy/usdc-100k-unsigned-txs.json`, built by `scripts/build-usdc-100k-payload.mjs` and committed by `deed-hashes`, is a separate payload for a direct Aave V3 USDC drawdown on a funded collateral account. It does not touch the WETH payload and claims no shared nonce sequence.

- Inputs declared: collateral account and `onBehalfOf` = Ballet `0xc82A…46cf` (provider default), collateral WETH supplied by that account (default 160 WETH; minimum for 100,000 USDC at HF 2.0 and 84% LT is 144.58 WETH at the referenced $1,646.77 ETH price), USDC variable debt, interest rate mode 2, referral 0, E-Mode forced to 0 via `setUserEMode(0)`, so no e-category is assumed. No credit delegation is needed for the direct route; a delegated alternative with `approveDelegation(delegatee, 100000000000)` on variableDebtUSDC is included as an unsequenced template with the delegatee left to name. Direct Aave Pool calls only — there is no custom pool-deposit/withdraw wrapper; borrowed USDC lands in Ballet and any dev payout is a separate `USDC.transfer(dev, tranche)` afterwards.
- Sequenced transactions (no nonces claimed): bounded `WETH.approve(Pool, 160 WETH)`, `Pool.supply(WETH, 160 WETH, Ballet, 0)`, `Pool.setUserEMode(0)`, `Pool.borrow(USDC, 100000000000, 2, 0, Ballet)` (selector `0xa415bcad`). Projected HF at the reference price 2.2133. `authorizedBorrowingUsdc` and `authorizedBorrowingWeth` stay 0 until signed.
- Repay loop template: approve Pool for amount, `repay(USDC, amount, 2, Ballet)`, then `withdraw(WETH, collateral)` only after debt is zero.
- The 500,000 USDC `0xa415bcad` borrow (selector `0xa415bcad`, amount `500000000000`) stays a separate unsequenced template (minimum ~722.92 WETH collateral at the reference price) and must not be merged into or broadcast with the 100,000 USDC set.
- Pre-sign gates recorded in the file: Ballet live WETH balance >= 160 WETH, re-read pending nonce, decoded Ballet calldata matches the four calls, live Aave reserve/health checks (HF after draw >= 2.0, E-Mode 0), and the fork-preflight owner gate green before signing. Keep `usdc500kBorrowTemplate` quarantined and out of the signed set.
- Provenance block in the file carries the refreshed Solc 0.8.19 / Paris / optimizer 200 deed hashes and the bridge creation SHA-256 `d157ae16…c792`.
- CI provenance: the three skipped Foundry suites are the financing suites (`EWBFundedDelegatorMainnetFork`, `EWBLiveDrawdownReadinessMainnetFork`, `EWBOriginationRoutesFork`), skipped because `MAINNET_RPC_URL` is empty in the forge Test step and `LIVE_*` variables are unset; `fork-preflight` still waits on the unset `APPROVED_ACTIVATION_IMPLEMENTATION` for a deployed implementation.

## Known production caveats (documented, not code blockers)

- **H-01**: the collection has no on-chain mint restriction on #761/#871; a third-party mint ends `enforced()`. Enforce contractually or accept the risk in writing before financing.
- **M-03**: stated face (315 ETH/right, 630 ETH) is separate from the live oracle floor (4.29 ETH); no read gives a 315 ETH valuation.
- **L-01**: build step 12 at signing, not beforehand; verify `getLock(1).expiresAt == authority.expiresAt()`.
- Financing stays separate: no Aave collateral, delegation, WETH borrow or USDC draw is part of this sequence (latest read: Ballet USDC 1.324975, Aave USDC liquidity 665,950,189.072676, Ballet Aave collateral 0 at block 26,747,866).
