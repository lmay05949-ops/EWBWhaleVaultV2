# Remediation status — three-right EWB lock

Status: **HOLD**. Nothing here has been deployed, signed, minted, transferred
or approved on chain. Everything below is source and fork-tested code in this
repository; the live contracts `0x0c06…e3A4` (collection), `0x7048…07529`
(verified vault), `0x7B9f…9A08` (unverified clone) and `0x5a82…1bEe` (oracle)
are unchanged.

## 1. What each finding now has

| Finding | Fix | Source | Proof in tests |
| --- | --- | --- | --- |
| F-1 the collection does not enforce the vault lock | The collection is not replaced and not claimed to enforce the lock. The fresh vault reserves a right before mint and binds it to the **actual** minted token ID, so no guessed ID is booked; minting stays the collection's random-ID public mint. Collection-owner cooperation (pause or airdrop) is still an operational step, not a code change. | `EWBWhaleVaultFresh.reserveRight` / `bindRight`; `REMEDIATION-SPEC.md` R3 | `testForkCollectionMintAndPausedBehaviour`, `testReserveBeforeMintThenBindActualId` |
| F-2 verified vault `tiersLocked == true` | A fresh source is provided; tiers are unlocked at construction and can be frozen with `lockTiers()`. | `EWBWhaleVaultFresh.setTokenTiers` / `lockTiers` | `testThreeRightsLockWithPerTierFloors`, `testInvalidTierIsRejected` |
| F-3 single 4.29 ETH floor cannot price 22 and 315 ETH | Each right is priced against **its own tier floor** from `oracle.getTierFloorETH(tier)`. The ±5% rule is unchanged and face-relative: 22 ETH accepts 20.9–23.1 ETH, 315 ETH accepts 299.25–330.75 ETH. Missing, stale or zero floor reverts `Unavailable()` and is never read as zero. The fresh oracle keeps a floor per tier and its no-TWAP cap defaults to 500 ETH so the 315 ETH floor can be set; a TWAP source, when configured, is cross-checked at ±5%. | `EWBWhaleVaultFresh._checkFace` / `_tierFloor`; `EWBFloorOracleFresh` | `testOneFloorCannotPriceBothTiers`, `testDeviationBoundaries`, `testMissingStaleAndZeroFloorRevertsUnavailable`, `testStaleOrZeroEthUsdRevertsUnavailable`, `testNoTwapCapAndTwapDeviation` |
| F-4 duplicate token IDs double-count face | Duplicates are rejected within one call and across calls. | `EWBWhaleVaultFresh._validateBatch`, `setTokenTiers`, `tokenIdLocked` | `testDuplicateTokenIdsAreRejected` |
| F-5 tiers unvalidated, no 636/640 exclusion, no owner/existence check | Tiers must be 0–3 (EPIC 0, SUPER_RARE 1, RARE 2, STANDARD 3); `[1,0,0]` prices 22 / 315 / 315 ETH; any other tier is refused. 636 and 640 are refused on-chain. `ownerOf` must answer and return the administrator wallet `0xc82A…46cf`; an unminted token is refused (the collection publishes no unminted record). | `EWBWhaleVaultFresh.setTokenTiers`, `_tokenOwner`, `_validateTokenForLock` | `testTokenIds636And640AreExcluded`, `testInvalidTierIsRejected`, `testTokenMustBeMintedTieredAndOwnedByAdmin` |
| F-6 missing debt guard, swallowed callback, undeclared cap | `TOTAL_CREDIT_ETH` (6,391 ETH) and a 700 ETH per-lock maximum are enforced; a lock needs a purpose and a future expiry (or a recorded zero-expiry decision). Unlock, liquidation and revalue read the bridge; unlock is refused while debt is outstanding; revalue is refused below `requiredFaceETH`; a failing bridge read or `onLock`/`onUnlock` callback reverts the vault's call. The LTV is the bridge owner's discretionary `ltvBps` setting (it is locked while USDC is outstanding), so the required face is derived from the current LTV rather than a fixed ratio. | `EWBWhaleVaultFresh.unlockMintingRights`, `liquidateLock`, `revalueLock`, `_debtOf`, `_requiredFace`, `_onLock`, `_onUnlock`; `EWBCreditBridge.whaleVault` / `outstandingDebt` / `requiredFaceETH` / `onLock` / `onUnlock` | `testUnlockRefusedWhileDebtOutstanding`, `testBridgeFailuresAreSurfacedNotSwallowed`, `testRevalueRefusedBelowBridgeRequirement`, `testBatchAndTotalLimits`, `testPurposeAndExpiry`, `testWhaleVaultOutstandingDebtAndRequiredFaceViews`, `testRequiredFaceFollowsTheDiscretionaryLtv` |
| F-7 credit bridge miswired | `setCreditBridge` is owner-only, one-time, refuses a non-contract, and accepts the bridge only when its `whaleVault()` points back at the fresh vault. | `EWBWhaleVaultFresh.setCreditBridge` | `testCreditBridgeIsVerifiedAndSetOnce` |
| F-8 ERC-6551 implementation not deployed | The fresh vault refuses an implementation with no code, creates each token's account through the canonical registry `0x0000…5758`, refuses an account with no code, and requires `token()` to bind chain 1, the collection and the token ID. WETH backing is read per account by `EWBBackingVerifier`; empty code prints `Not deployed`, never zero backing. On the live chain the recorded implementation `0xCe3f…f0FC` still has 0 code bytes — it must be deployed before accounts exist. | `EWBWhaleVaultFresh._boundAccount`; `EWBBackingVerifier` | `testAccountMustExistAndBeBound`, `testBackingIsReadPerAccountAndNotDeployedIsNotZero`, `testThreeRightBackingIsSummedOnlyWhenAllConfirmed`, `testForkThreeRightsInERC6551EndToEnd` |
| F-9 collection value / ownership | Recorded as evidence in `DEEP-AUDIT-THREE-RIGHTS.md`; collection unchanged. | — | `testForkCollectionMintAndPausedBehaviour` |

## 2. Locking, minting and the ERC-6551 account

The three rights are **22 ETH / 315 ETH / 315 ETH (652 ETH)**; each right has
its own ERC-6551 account and its own WETH backing, never pooled.

- **The token needs an ID before it can be locked by ID, and the ID does not
  exist before the mint.** The collection mints random IDs from its private pool
  (`mint`, `airdropList`, `airdropUser`), and it does not read any vault
  (F-1). The fresh vault therefore supports both orders:
  1. **Lock after mint (by ID).** Mint the actual token IDs to the
     administrator wallet, then `lockMintingRights(ids, purpose, expiresAt)`.
     Each ID is read with `ownerOf`, must not be 636 or 640, and must be
     tiered; its ERC-6551 account is created and bound.
  2. **Reserve before mint, bind after.** `reserveRight(tier, purpose,
     expiresAt)` records the right and its face with **no token ID**;
     `bindRight(lockId, tokenId)` names the actual minted ID afterwards. The
     ERC-6551 registry's `createAccount` does not require the token to exist,
     but the account address is derived from the token ID, so the vault does
     not pre-book a guessed ID: the account is created at bind time for the
     actual token ID.
- **Liquidation is held in the ERC-6551 account.** `liquidateLock` marks the
  lock liquidated (past its term, or while bridge debt stands), moves no ETH,
  no WETH and no token, and names the token's own account as the liquidation
  recipient (`liquidationRecipient`). The WETH backing sits in the account and
  is read there; the vault never pays an EOA.
- **WETH is 1:1 redeemable ETH by `withdraw`, not USDC and not cash in the
  vault.** On the fork, `testForkThreeRightsInERC6551EndToEnd` deposits 22 /
  315 / 315 WETH into the three accounts from the accounts themselves,
  confirms all three independently, then withdraws 1 WETH from account 1 and
  confirms the ETH arrives in that account, not the administrator's EOA, and
  that account 2 still holds 315 WETH.

## 3. Tests and how they run

- `forge test` runs the unit suite in `test/ThreeRightsRemediation.t.sol`
  (`ThreeRightsRemediationTest`), no fork required, against mock collection,
  mock registry (same proxy bytecode and footer layout as the canonical
  registry), mock Chainlink feed, mock WETH and a mock credit bridge.
- With `FORK_RPC_URL` set (CI does this), the same file runs
  `ThreeRightsForkRemediationTest` against Ethereum Mainnet: the real
  collection `0x0c06…e3A4`, the real canonical registry and real WETH. It
  mints actual random IDs, locks the three agreed rights in the fresh vault,
  funds the three ERC-6551 accounts, verifies the backing and exercises the
  collection's mint/paused/airdrop behaviour. Nothing is broadcast: a fork
  test changes only the fork.
- `test/EWBCreditBridge.t.sol` covers the bridge guard views
  (`whaleVault`, `outstandingDebt`, `requiredFaceETH`, callbacks).

## 4. What is still required before anything is signed (R6)

1. **Deploy the fresh contracts** (not done here, no sender or key involved):
   - `EWBTokenBoundAccount` — record its deployed address, code and
     verification; the old predicted `0xCe3f…f0FC` is not deployed.
   - `EWBFloorOracleFresh(ethUsdFeed)` — record the Chainlink ETH/USD feed
     used, its decimals and the per-tier floors set.
   - `EWBWhaleVaultFresh(oracle, implementation)` — check `owner()` is
     `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` and the tier table is
     empty (`tiersLocked() == false`).
   - The credit bridge, and then `setCreditBridge(bridge)` only after reading
     `bridge.whaleVault() == vault`.
2. **Set and record the tier floors:** EPIC 315 ETH, SUPER_RARE 22 ETH (and
   RARE 10 / STANDARD 1 if those tiers are used), read back their `setAt`
   and freshness (`manualFloorMaxAge` 7 days).
3. **Mint the three rights** with the collection owner's cooperation (pause
   the collection while minting, or airdrop to the admin wallet), read the
   actual token IDs from `Mint` events, confirm none is 636 or 640, and
   confirm `ownerOf` is the admin wallet.
4. **Set tiers `[1,0,0]`** for the three IDs, lock `[22, 315, 315]` (or
   reserve and bind), and confirm `totalLockedFaceETH()` is 652 ETH and each
   account's `token()` binding.
5. **Deploy `EWBBackingVerifier`** and fund each ERC-6551 account with its own
   WETH (22 / 315 / 315) after its code exists; read back `readThree` —
   all three `Backed`, total 652 WETH, accounts distinct. Any "Not deployed"
   is not backing.
6. **Collection-owner cooperation** stays separate from the admin wallet: the
   collection owner is `0xCbe253E5363C13bff96974BDA6fA0cc25D949696`;
   `setPaused`/airdrop are theirs. The collection does not enforce the vault's
   lock, so a lock-before-mint claim needs the pause or a named minter.
7. **Review on Etherscan** each exact transaction (target, function, arguments,
   value, chain ID 1, nonce, gas) before signing; no private key or seed
   phrase is shared, and status stays **HOLD** until then.
