# Two 315 ETH locks on WhaleVault V2 (the clone 0x7B9f…9A08)

Read live: clone `owner()` = Ballet, `oracle()` = `0x5a82…1bEe`, `tiersLocked`
false, `lockCount` 2 (636 and 640). `calculateFaceValue([761])` and
`calculateFaceValue([871])` on the clone both return **1 ETH** — they sit at
tier 3, not the 315 ETH tier. Tier 0 (held by 636/640) is the 315 ETH tier.

Why the oracle must change first: the live oracle's `ewbPool` is
`0x86CafD03…897F`, which has code but answers no Uniswap `observe()`, so
`setManualFloor` always hits the no-TWAP catch and is capped at 50 ETH — a
315 ETH lock would then fail WhaleVault's ±5% MEV check.

## Setup, all from Ballet

1. **Deploy a fresh EWBGorillaOracle** with constructor `(_ewbPool = 0x0000…0000,
   _owner = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf)`. With `ewbPool` zero
   the TWAP branch is skipped, so the manual floor is uncapped. Source is the
   verified one at `0x5a82…1bEe` (Sourcify matchId 43136215, GPL-3.0, 0.8.19).
   Record the address as `O2`.
2. **Clone `setOracle(O2)`** — simulated success from Ballet.
3. **`O2.setManualFloor(315000000000000000000)`** — accepted, fresh 604,800 s.
   (`useManualFloor` becomes true here; before this call the new oracle's
   `getFloorPriceETH()` reverts because `ewbPool` is zero.)
4. **Clone `setTokenTiers([761,871],[0,0])`** — moves both IDs from tier 3
   (1 ETH) to tier 0 (315 ETH). Tiers are not locked on the clone.
5. **Clone `lockMintingRights([761], "EWB Deed Security Pledge", 1861808927)`**
   → lock ID 3, face 315 ETH.
6. **Clone `lockMintingRights([871], "EWB Deed Security Pledge", 1861808927)`**
   → lock ID 4, face 315 ETH.

Each lock call also notifies the clone's credit bridge `0x4e66…4d58`; that
bridge holds only 0.03 ETH, so its `onLock` payout is limited to that balance.

Caveat: the clone's source is unverified; simulate each call from Ballet before
signing.
