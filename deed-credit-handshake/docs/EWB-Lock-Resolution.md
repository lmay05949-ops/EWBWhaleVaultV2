# Sorting out the 761 / 871 security lock (HOLD)

Status: **HOLD / NO-GO.** Read-only analysis; nothing signed, deployed or sent.
Reads at block 26,721,688 (Ethereum Mainnet) plus verified sources (Whale V1
Sourcify 51382923, EWBGorillaOracle Sourcify 43136215). No contract modified.

## The problem

The wrapper `EWBDeedCreditHandshake` hardcodes `WHALE = 0x7048…07529` (Whale V1),
requires a lock over exactly rights 761 and 871 (both unminted, tier Epic = 0,
locked, `tokenIdToLockId` = that lock, active, expiry ≥ 730 days, face 630 ETH).

Whale V1 cannot produce that lock any more:

- `tiersLocked()` on V1 is **true**; verified source `setTokenTiers` requires
  `!tiersLocked`, so tiers can never be assigned again on V1. Only token 1 has a
  tier (8); 761 and 871 are unassigned.
- `lockMintingRights` calls `_getTierFloorWei(tokenId)` first, which reverts
  `TierNotAssigned(761)` (selector `0x7acb76dc`). V1 `lockCount` is 0.
- `lockMintingRights` also calls the oracle without try/catch: the floor is
  currently stale (`manualFloorETH` 4.29 ETH set at 1796540843, `manualFloorMaxAge`
  604,800 s), so it reverts "Manual floor price is stale — owner must update";
  and it enforces a ±5% deviation between the batch average tier floor (315 ETH)
  and the oracle floor.

## The available existing vault: the V2 clone 0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08

Read at block 26,721,688:

| Read | Value |
| --- | --- |
| `owner()` | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` (Ballet) |
| `paused()` | false |
| `oracle()` | `0x5a82a37899219f58cBd21D7F1873554eb5A21bEe` (EWBGorillaOracle) |
| `creditBridge()` | `0x4e66693a6331788036e25b39d71e2ae82be64d58` |
| `tiersLocked()` | **false** |
| `lockCount()` / `totalLockedFaceETH()` | 2 / 630 ETH |
| `tokenTiers(761)`, `tokenTiers(871)` | unassigned (0, false) |
| `isMintingRightLocked(761/871)` | false |
| Lock 1 | ids [636, 640], face 630 ETH, active **false**, expires 1823701916, "WhaleVault Protocol Collateral Lock" |
| Lock 2 | ids [636, 640], face 630 ETH, active **true**, expires 0 (no expiry), "EWB-V2-Epic-Collateral" |

Existing locks 1 and 2 (636/640) are left untouched; a new lock would be
**lock ID 3**. The clone is not a proxy and has no verified source code (audit
caveat); its live views answer the same ABI the wrapper calls.

## Resolution: use the clone for the security lock

All calls from Ballet `0xc82A…46cf`, simulated with `eth_call` at block 26,721,688:

1. **Refresh the oracle floor at 315 ETH** — `EWBGorillaOracle.setManualFloor(315000000000000000000)`
   (315e18). Simulation succeeds. Verified source: with `ewbPool == 0` the
   `MAX_MANUAL_FLOOR_NO_TWAP` 50 ETH cap is inside the `ewbPool != 0` branch, so
   it does not apply; `getFloorPriceETH()` then returns 315 ETH for
   `manualFloorMaxAge` (604,800 s) and the WhaleVault ±5% check sees 0% deviation
   against the 315 ETH tier floor. (Do not call `executePool()` before this: the
   queued pool `0x86cafd03d427681ce9b6854392bdb13d7290897f` is execute-able —
   queued 1796644355, 48 h timelock passed — but enabling a pool adds a TWAP
   cross-check to `setManualFloor`.)
2. **Assign Epic tier on the clone** — `setTokenTiers([761, 871], [0, 0])`.
   Simulation from Ballet returns success (`0x`); `tiersLocked` is false.
3. **Lock the rights on the clone** — `lockMintingRights([761, 871], "EWB 730-day security pledge", expiresAt)`
   with `expiresAt ≥ block.timestamp + 730 days`. Once step 2 is mined, the tier
   check passes and the face is 2 × 315 ETH = 630 ETH; the fresh 315 ETH oracle
   floor passes the deviation check. Expected `lockId` = 3.
4. **Point the wrapper at the clone** — change `WHALE` (now a constant) in
   `EWBDeedCreditHandshake` from `0x7048…07529` to `0x7B9f…9A08` (or make it a
   constructor argument), then recompile (0.8.19, paris, optimizer 200, viaIR),
   refresh the Etherscan package and deploy. The wrapper's `_security` checks
   (`owner() == Ballet`, not paused, `tokenTiers` tier 0 assigned,
   `isMintingRightLocked`, `tokenIdToLockId == lockId`, `getLock` ids 761/871,
   face 630 ETH, active, lock expiry ≥ expiry) are satisfied by the clone after
   steps 2–3. The clone's source being unverified is the standing residual risk.

If the clone is not acceptable as the security vault, the alternative is a new
vault deployment with tiers unlocked — which contradicts "retain the deployed
vaults / no replacement vaults" and is a separate owner decision.

## Owner decision (27 Dec 2026): no clones — the security is the unminted rights

The owner has ruled out the V2 clone `0x7B9f…9A08`. The security is the minting
rights 761 and 871, which are unminted (not in circulation; `ownerOf` reverts
"nonexistent token" on the NFT), secured on the verified Whale vault.

That makes the Whale V1 tier lock the whole blocker, because V1 has no path left:

- V1 `tiersLocked() = true`, `setTokenTiers` reverts, `lockMintingRights`
  reverts `TierNotAssigned(761)`, and the only tiered token is token 1
  (tier 8 → Standard floor 1 ETH). No V1 call can produce a 630 ETH lock over
  761/871.

Without using the clone, only two routes remain:

1. **Fresh deployment of the verified EWBWhaleVault source** (not a clone of the
   unverified WETH-pair vault; the Sourcify 51382923 source, constructor
   `(address _oracle)`): tiers start unlocked, so Ballet can
   `setTokenTiers([761, 871], [0, 0])`, refresh the oracle floor
   (`setManualFloor(315e18)`; `ewbPool` zero so no 50 ETH cap, 0% deviation on
   the 315 ETH tier floor) and `lockMintingRights([761, 871], purpose, expiry ≥
   now + 730 days)` → face 630 ETH. The wrapper's `WHALE` must point at the new
   address (same code change as the clone route). Cost: one vault deployment
   signed by Ballet; V1 stays untouched. This is a new deployment even though it
   is the verified source — it conflicts with "no replacement vaults" only in
   the sense that a new address must exist.
2. **No vault lock at all — deed-only security.** Amend the wrapper to make the
   Whale lock check optional (e.g. accept `lockId == 0` and verify only that
   761/871 are unminted on the NFT and that the deed/evidence hashes commit the
   grantor's covenant), so the 761/871 security is contractual (deed) with no
   on-chain lock. No vault deployment, but nothing on chain then prevents
   minting, transfer or a competing pledge of the same rights; the wrapper's
   lock check would no longer be a chain guarantee.

Deploying the verified source (route 1) is the only route that keeps an on-chain
lock over 761/871 on a verified, non-clone vault. Nothing signed or sent; HOLD.

## Oracle restriction checked against the verified source (block 26,721,727)

The concern that a 50 ETH manual-floor cap would make `setManualFloor(315e18)`
revert is not the current behaviour. Verified EWBGorillaOracle source
(Sourcify 43136215), `setManualFloor`:

```
if (ewbPool != address(0)) {
    try this.getTWAPFloorExternal() ... catch {
        require(_floorETH <= MAX_MANUAL_FLOOR_NO_TWAP, "Floor exceeds no-TWAP cap: max 50 ETH when TWAP unavailable");
    }
}
```

- `MAX_MANUAL_FLOOR_NO_TWAP` (50 ETH) is enforced **only inside the
  `ewbPool != address(0)` branch**, and only in the catch when the TWAP read
  reverts. While `ewbPool() == address(0)` the check is skipped entirely.
- Read at block 26,721,727: `ewbPool()` = zero, `pendingPool()` = `0x86cafd03…897f`
  (queued at 1796644355, the 48 h `POOL_TIMELOCK` has elapsed), `useManualFloor()`
  = true, `manualFloorETH()` = 4.29 ETH, `manualFloorSetAt()` = 1796540843
  (stale), `manualFloorMaxAge()` = 604800 s.
- `eth_call` `setManualFloor(315000000000000000000)` from Ballet at that block
  returns success (`0x`), as do 4.29 ETH and 50 ETH. So with the pool unset the
  315 ETH floor can be set, it is fresh for 604,800 s, and WhaleVault's ±5%
  MEV check against the 315 ETH tier floor sees 0% deviation.
- Ordering caution: `executePool()` is now callable (simulated success from
  Ballet). Once `ewbPool` is set, `setManualFloor` cross-checks the TWAP and
  rejects a >5% deviation, and falls into the 50 ETH catch when `observe()`
  reverts. So either set the 315 ETH manual floor **before** calling
  `executePool()`, or leave the pool unset until the lock is created and the
  draw is done.
- A fresh EWBWhaleVault deployment still needs separate transactions — deploy
  (constructor `(address _oracle)`), `setTokenTiers([761,871],[0,0])`,
  `lockMintingRights([761,871], purpose, expiry)` — three Ballet signatures,
  plus `setManualFloor(315e18)` on the oracle, unless an atomic initializer is
  added to the new vault. The "one Ballet signature" applies only to the final
  `bindAndDrawAsBallet` drawdown after all setup exists.

## Route 1 execution sequence (recorded, unsigned)

1. `EWBGorillaOracle.setManualFloor(315000000000000000000)` — keep `ewbPool`
   unset; simulation passed at block 26,721,727.
2. Deploy a fresh EWBWhaleVault from the verified source, constructor
   `(address _oracle)` with the existing oracle `0x5a82…1bEe`. Its `owner` is
   the immutable `BALLET_WALLET`, `lockCount` starts 0 (lock ID 1), no bridge is
   set.
3. `setTokenTiers([761, 871], [0, 0])` on the new vault (Epic).
4. `lockMintingRights([761, 871], purpose, expiresAt ≥ now + 730 days)` — face
   630 ETH designated value (contractual, not Aave collateral).
5. Recompile `EWBDeedCreditHandshake` with `WHALE` = the new vault address,
   `provider_` = Ballet, `whaleHash_` = the new vault's runtime code hash
   (read `extcodehash` after deployment; it equals V1's
   `0x707a799d…bf0e27` only if the bytecode matches), `nftHash_` = `0xacb48009…fae0`;
   deploy and verify on Etherscan.
6. Supply genuine external WETH to Aave with `onBehalfOf = Ballet`
   (~14.97 WETH at the last pricing) and have Ballet sign
   `approveDelegation(deployedWrapper, 10000000000)` on `0x72E9…D004`.
7. Ballet sends `bindAndDrawAsBallet((deedHash, evidenceHash, termsHash, lockId,
   expiry, deadline))` → 10,000 USDC to Ballet.

Timing caveats: the manual floor is fresh for `manualFloorMaxAge` = 604,800 s
(7 days) and the wrapper re-checks it (`_oracle`) at bind, accept and every
draw, as well as WhaleVault's `lockMintingRights` checking it — if setup spans
more than 7 days, call `setManualFloor(315e18)` again before the lock and before
the draw. The wrapper requires `floorEth <= 315 ether` (equal is allowed) and a
fresh Chainlink ETH/USD price (`chainlinkMaxAge` 3,600 s). Keep `ewbPool` unset
throughout; `executePool()` is callable but unnecessary, and while
`useManualFloor` is true reads return the manual floor. `getFloorPriceETH()`
must not be stale at the final draw. Nothing in this sequence is signed or
sent.
