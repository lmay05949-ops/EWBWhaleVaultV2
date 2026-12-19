# Audit as you go — two 22 ETH locks (44 ETH), read-only

2026-12-19. Every entry is a read or an `eth_call` simulation at a named
pinned block on Ethereum Mainnet (`https://ethereum-rpc.publicnode.com`). No
transaction was signed, sent or broadcast; no wallet was connected. Where a
document and a read disagree, the read is recorded and the document is flagged.
The fork suite is `test/ForkTwoLocks.t.sol`; it was not executed here (no
shell) and is to be run with `forge test` when `FORK_RPC_URL` is set.

## Method

- One pinned block per read set; the block and the block timestamp are shown
  with each entry.
- State-changing functions (`lockMintingRights`, `unlockMintingRights`) are
  only simulated with `eth_call` from the owner wallet; the simulation writes
  nothing on chain.
- A failed read is recorded as Unavailable (or its revert data), never as 0.
- Every figure below is from a read; nothing is inferred from an ABI.

## Entries

| # | Block | Check | Read / result |
| --- | --- | --- | --- |
| A-01 | 26666736 | ETH and WETH over every EWB address | ETH 0 everywhere except the owner wallet 0.000193226908279146 and the V2 credit bridge `0x4e66693a6331788036e25b39d71e2ae82be64d58` 0.03; WETH 0 everywhere |
| A-02 | 26666744 | WETH reserve, PoolDataProvider `0x0a16…bECD` | LTV 8100 bps, threshold 8400 bps, bonus 10500 bps, factor 1500 bps, collateral true, borrowing true, active true, frozen false |
| A-03 | 26666744 | AaveOracle `0x5458…a0c2` | WETH 1,541.68647856 USD (raw `0x23e52ae0b0`), USDC 0.99995158 USD |
| A-04 | 26666748 | `ownerOf(636)`, `ownerOf(640)` on NFT `0x0c06…e3A4` | both `0xc82A59594560A3010F336ebe2e9CC4794DCD46CF` |
| A-05 | 26666748 | Canonical registry `account(0xCe3f…f0FC, salt 0, chain 1, NFT, 636/640)` | `0x58Ab…EbeF` and `0xcd4f…DC0A`, matching the predictions; code size 0 on the implementation and both accounts; nonce 0; 0 ETH |
| A-06 | 26666885–91 | Verified `EWBWhaleVault` `0x7048…7529` | owner `0xc82A…`; paused false; `lockCount()` **0**; `totalLockedFaceETH()` 0; `getVaultStats()` 0, 0, 0; **`tiersLocked()` true**; `tokenIdLocked(636)/(640)` false; `getLock` none |
| A-07 | 26666934 | `tokenTiers(tokenId)` returns `(uint8 tier, bool assigned)` | Verified vault: 1 → (8, true); 2 → (0, **false**); 636 → (0, **false**); 640 → (0, **false**). Clone `0x7B9f…9A08`: all (0, true) |
| A-08 | 26666885–91 | `calculateFaceValue` | Verified: `[1]` 1 ETH (USD 1,542.83690567); `[636]` and `[640]` revert `TierNotAssigned(636)` / `(640)`. Clone: `[1]`, `[2]`, `[636]`, `[640]` all 315 ETH (USD 485,993.62528605) |
| A-09 | 26666900 | `lockMintingRights` simulated from the owner | Verified: `[636]`/`[640]` revert `TierNotAssigned`; `[1]` reverts `"MEV: price deviation >5%"`. Clone: `[636]`/`[640]` revert `TokenIdAlreadyLocked` |
| A-10 | 26666885–91 | Clone `0x7B9f…9A08` (unverified source) | owner `0xc82A…`; paused false; `lockCount()` **2**; `totalLockedFaceETH()` **630 ETH**; `getVaultStats()` 2, 630 ETH, 971,987.25 USD; `tiersLocked()` false; `tokenIdToLockId(636)/(640)` 2; `tokenIdLocked` true / true; lock 1 ids [636, 640], 630 ETH, active false, expiresAt 1823701916, "WhaleVault Protocol Collateral Lock"; lock 2 ids [636, 640], 630 ETH, active true, no expiry, "EWB-V2-Epic-Collateral"; ETH 0 |
| A-11 | 26666930 | `EWBGorillaOracle` `0x5A82…1bEe` | owner `0xc82A…`; `useManualFloor()` true; `manualFloorETH()` 4.29 ETH; `manualFloorSetAt()` 1797585323 (age 128,292 s < `manualFloorMaxAge()` 604800 s); `MANUAL_FLOOR_MAX_DEVIATION_BPS()` 500; `chainlinkMaxAge()` 3600; `getFloorPriceETH()` 4.29 ETH; `getFloorPriceUSD()` 6,618.7703253243 USD; `getETHUSDPrice()` 1,542.83690567 USD |
| A-12 | 26666930 | Oracle pool | `ewbPool()` **0** → `getTWAPFloorExternal()` reverts `"Pool not set"`; `pendingPool()` `0x86cafd03d427681ce9b6854392bdb13d7290897f`; `poolQueuedAt()` 1796644355; `POOL_TIMELOCK()` 172800 → elapsed 1,069,260 s, so `executePool()` is available to the owner |
| A-13 | 26666930 | Chainlink ETH/USD feed `0x5f4ec3df9cbd43714fe2740f5e3616155c5b8419` (via `ETH_USD_FEED()`) | `latestRoundData()` answer 154,283,690,567 (1,542.83690567 USD); updated 1797710699 → 2,916 s before the block timestamp; fresh against `chainlinkMaxAge` 3600 s |
| A-14 | 26666904 | Owner wallet | nonce 685; 0.000193 ETH; 1.324975 USDC; 0 WETH; 0 aEthWETH; `getUserAccountData` collateral/debt/available 0, health ∞ |
| A-15 | 26666744 | Aave WETH price at the earlier block | 1,541.68647856 USD (the 48 ETH projection in `48-ETH-LOCK-ASSESSMENT.md` used it: $74,000.95 collateral, $59,940.77 capacity); at block 26666930 the price read 1,542.83690567 USD |
| A-16 | 26666990 | Verified vault storage layout, read with `eth_getStorageAt` | slot 0 = 1; slot 1 = `0x5a82…1bee` shifted by 8 bits (the oracle in a packed slot with a zero bool); slots 2 and 3 = `0x6ef4…9d41` (the credit bridge and delta vault); slot 6 = 1; others 0. The `tokenTiers` mapping is at **slot 8**: `eth_getStorageAt(keccak256(abi.encode(uint256(1), 8)))` reads `0x0108` = tier 8 in the low byte, assigned true in the next byte — the packing seen through `tokenTiers(1)` = (8, true) |
| A-17 | 26666990 | Token 636 and 640 at the `tokenTiers` slot 8 | both storage slots read 0 (tier 0, assigned false) — the same as `tokenTiers(636)` / `(640)` |

## Findings recorded while reading

| # | Finding | Evidence | State |
| --- | --- | --- | --- |
| F-01 | The verified vault cannot record either 22 ETH lock today: 636 and 640 are unassigned (tier 0, assigned false) and `tiersLocked` is true, so `lockMintingRights` reverts `TierNotAssigned`. | A-06, A-07, A-09 | open (owner's tier problem) |
| F-02 | A lock on the verified vault for the 22 ETH tier needs the oracle floor within 5% of 22 ETH: the vault checks the batch average against the floor (SNAPSHOT_MAX_DEV_BPS 500). Today the floor is 4.29 ETH and even the tiered token 1 (1 ETH) reverts `"MEV: price deviation >5%"`. | A-09, A-11 | open (owner-only `setManualFloor`) |
| F-03 | The clone's two lock records both name token IDs 636 and 640 (630 ETH face each), the tokens read `tokenIdLocked` true, and `tokenIdToLockId` 2 for both: a fresh lock on the clone reverts `TokenIdAlreadyLocked`. Its 630 ETH is a record, not ETH held (ETH 0). | A-10 | open (owner must unlock lock 2 to reuse the clone) |
| F-04 | The clone's tier mapping differs from the verified vault's: clone tier 1 = 10 ETH, tier 2 = 22 ETH; verified tier 1 = 22 ETH, tier 2 = 10 ETH; tier 0 = 315 ETH on the clone and on the verified vault's floor branch (but the verified vault has no assigned tier for 636/640). | A-07, A-08; `EWB-Vault2-Etherscan-Verification.md` §3 | read |
| F-05 | The 22 ETH is a recorded face, not custody: `lockMintingRights` is non-payable, both vaults hold 0 ETH, and the only ETH in the system is the V2 bridge's 0.03. | A-01, A-06, A-10 | open (arrangement decision) |
| F-06 | A lock on either vault credits no bridge: the verified vault's `creditBridge()` is `0x6EF4…9D41` (no verified source), the verified bridge `0xb414…BA57` holds 0 ETH and its immutable `whaleVault` is `0x2E4C…2738D`. | A-01, A-06, A-10; `EWB-Funnel-Audit.md` | open |
| F-07 | The ERC-6551 accounts do not exist: the recorded implementation `0xCe3f…f0FC` and both predicted accounts have no code and 0 ETH; the ERC-6551 ring-fence is undeployed and its source carries open findings. | A-05; `AUDIT-6551.md`, `ERC6551-RINGFENCE.md` | open |
| F-08 | Document inconsistency: `EWB-Audit-Consolidated-Reply.md` R-3 says the deployed tier numbering has "tier 1 = RARE"; the verified-source table (`EWB-Deployed-Vault-Source-Findings.md` §R-3) and the V2 bytecode read (`EWB-Vault2-Etherscan-Verification.md` §3) give tier 1 = SUPER RARE (22 ETH) on the verified vault and tier 1 = RARE (10 ETH) on V2. The 22 ETH tier is value 1 on the verified vault and value 2 on the clone. | A-07, A-08; the two documents | record; the read settles the mapping for the values tested (tier 0 and tier 8); tiers 1 and 2 come from the verified source's branches |
| F-09 | First reading corrected: the Chainlink feed's update is 2,916 s before block 26666930 (not 356 s) — still within `chainlinkMaxAge` 3600 s. | A-13 | corrected in the two plans |
| F-10 | First reading corrected: `tokenTiers` returns `(uint8 tier, bool assigned)`; the earlier count showed only the tier (0). 636 and 640 are `assigned = false` on the verified vault — the cause of `TierNotAssigned`. | A-07 | corrected in the two plans |

## Fork tests written for this audit (not run here)

`test/ForkTwoLocks.t.sol`, no imports, `FORK_RPC_URL` gate, default fork block
26666934:

1. `testForkVerifiedVaultBlocksBothLocks` — A-06, A-07, A-09 (tiersLocked true,
   unassigned 636/640, `TierNotAssigned` on `calculateFaceValue` and
   `lockMintingRights`).
2. `testForkOracleBlocksTheDeviation` — A-11, A-12, A-13 and the token 1
   revert `"MEV: price deviation >5%"`.
3. `testForkCloneRecordsBothTokensLocked` — A-10, A-09 (`TokenIdAlreadyLocked`,
   315 ETH per token, `tokenIdLocked` true).
4. `testForkNftOwnershipAndAccountsNotDeployed` — A-04, A-05.
5. `testForkTwo22EthLocksOnThePreparedVault` — forks the two 22 ETH locks as
   the owner once tiers are assigned (`TWO_LOCK_VAULT` and
   `FORK_BLOCK_NUMBER` env); asserts two distinct lock IDs, 22 ETH each,
   lockCount +2, totalLockedFaceETH +44 ETH, `isMintingRightLocked` true, and
   that unlocking one lock frees only its own token. It returns (passes) while
   the vault is not yet prepared.
6. `testForkLock636And640For44Eth` — **the fork that locks them for 44 ETH** on
   the deployed verified vault: writes the verified 22 ETH tier (value 1,
   assigned true) into the `tokenTiers` mapping at slot 8 for 636 and 640,
   mocks `getFloorPriceETH` at 22 ETH (the deviation check), then calls
   `lockMintingRights` twice as the owner; asserts two distinct lock IDs,
   22 ETH each, lockCount 2, totalLockedFaceETH 44 ETH, `tokenIdToLockId`
   636/640 = their own locks, `isMintingRightLocked` true, the NFTs stay in
   the owner wallet, and unlocking 636 leaves 640 locked. Run at block
   26666934; nothing is broadcast — both locks exist on the fork only.

Run: `FORK_RPC_URL=https://… FORK_BLOCK_NUMBER=26666934 forge test --match-contract ForkTwoLocksTest -vv`

Tests 1–4 and 6 assert the snapshot at block 26666934 and return (pass) when
`FORK_BLOCK_NUMBER` names another block — the repository's CI sets it to the
latest block, so they do not fail after the owner's preparation. Test 5 is
state-driven and runs at any block.

**Fork as you go, as of this commit**: tests 6 and 5 have not been executed
here (no shell). Test 6 is the 44 ETH fork: the two write points are a
`vm.store` to slot 8 and a `vm.mockCall` of `getFloorPriceETH` — both are the
fork's own state and neither is a claim that the deployed vault already has the
tiers, or that the oracle floor is 22 ETH.

## What the reads do not resolve (owner's)

- The contract path: the verified vault (tiers frozen, 636/640 unassigned) or a
  new deployment (the prototype freezes 636/640 in `FROZEN_TOKEN_1/2`).
- `setManualFloor` within 5% of 22 ETH and (if wanted) `executePool()` on the
  oracle — both owner-only, owner `0xc82A…`.
- `unlockMintingRights(2)` on the clone and setting tiers to value 2, if the
  clone path is chosen.
- Whether the 22 ETH is a recorded face (value 0) or a transfer into custody
  (the ERC-6551 ring-fence is undeployed).
- The signing package and the signatures themselves.
