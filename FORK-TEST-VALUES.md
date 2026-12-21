# Fork test values — EWBWhaleVaultV2

Recorded from the verified Forge run on commit **`729868c`** (job
`156554703702`, fork block 26675985, Foundry 1.11.0): **141 tests, 0 failed,
0 skipped**, of which **22 are Mainnet-fork tests**, all PASS. Values below are
the `forge test` gas figures from that run (the test function's own gas, not a
transaction estimate). The fork tests read the real Mainnet collection,
registry, Chainlink feed and oracle; the local fork test contracts are not
deployed. Nothing here was broadcast.

## ForkTwoLocks.t.sol — 6 fork tests, PASS

| Test | Gas |
| --- | ---: |
| `testForkCloneRecordsBothTokensLocked` | 4,591 |
| `testForkLock636And640For44Eth` | 4,503 |
| `testForkNftOwnershipAndAccountsNotDeployed` | 4,569 |
| `testForkOracleBlocksTheDeviation` | 4,547 |
| `testForkTwo22EthLocksOnThePreparedVault` | 21,072 |
| `testForkVerifiedVaultBlocksBothLocks` | 4,525 |

## EWB6551.t.sol — 2 fork tests, PASS

| Test | Gas |
| --- | ---: |
| `testForkBothAccountsBind636And640` | 1,477,359 |
| `testForkWithdrawReachesERC6551Account` | 3,031,876 |

## ThreeRightsForkRemediationTest — 3 fork tests, PASS

| Test | Gas |
| --- | ---: |
| `testForkCollectionMintAndPausedBehaviour` | 440,816 |
| `testForkFreshOracleReadsTheRealChainlinkFeed` | 1,065,645 |
| `testForkThreeRightsInERC6551EndToEnd` | 9,315,507 |

## EWBLifecycleFork.t.sol — 1 fork test, PASS

| Test | Gas |
| --- | ---: |
| `testForkBind4283WithLienFinanceRepayAndUnlock` | 12,099,115 |

State-driven: runs only if `ownerOf(4283) == OWNER`, deploys the real oracle,
vault, bridge and account on the fork, funds the account with ETH, sets the
lien, binds, finances 1 USDC, repays, checks the early unlock reverts, warps
365 days, releases the lien and unlocks.

## EWBDrawdownDelegateeForkTest — 10 fork tests, PASS

| Test | Gas |
| --- | ---: |
| `testForkDelegateeBorrowAndRepay` | 3,718,322 |
| `testForkDelegateeBorrowRevertsAboveCap` | 1,272,654 |
| `testForkDelegateeBorrowRevertsBelowHealthFloor` | 3,499,295 |
| `testForkDelegateeBorrowRevertsWithoutAllowance` | 3,006,989 |
| `testForkDelegateeBorrowRevertsWithoutCollateral` | 1,387,150 |
| `testForkDelegateeEmergencyCapStopsNewBorrows` | 3,469,123 |
| `testForkDelegateeFullBorrowForwardRepayCycle` | 3,844,505 |
| `testForkDelegateeOnlyOwner` | 1,354,865 |
| `testForkDelegateePartialRepaymentIsAccounted` | 3,894,852 |
| `testForkDelegateeReserveHoldsPrincipal` | 3,847,543 |

## Totals

| Suite | Fork tests | Gas (sum of test figures) |
| --- | ---: | ---: |
| ForkTwoLocks | 6 | 43,807 |
| EWB6551 (fork only) | 2 | 4,509,235 |
| ThreeRightsForkRemediation | 3 | 10,821,968 |
| EWBLifecycleFork | 1 | 12,099,115 |
| EWBDrawdownDelegateeFork | 10 | 29,295,298 |
| **All fork tests** | **22** | **56,769,423** |

The remaining 119 tests are local (unit) tests in the same run; the totals of
all 141 tests are in job `156554703702`. The deploy gas estimate for the four
fresh contracts is a separate figure (preflight: 0.001105 ETH dry run).
