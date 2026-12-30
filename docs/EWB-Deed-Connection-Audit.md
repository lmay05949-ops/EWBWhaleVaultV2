# EWB deed connection audit — Trademark Bridge → minting rights → Delta Neutral Vault → Aave

Read-only audit. Live reads at Ethereum Mainnet block **26,744,031**
(2026-12-30). Financial activation HOLD. Nothing signed or sent.
Checklist status: **0 of 7 fully verified**.

## Priority: source of `makeDeclaration` and `executeTransferToDeed`

### `makeDeclaration` — ABI audit complete, source still NOT available

* No Solidity source for the Trademark / Licence bridge exists in the
  repositories on this device or on Sourcify (not deployed). The full ABI was
  supplied and matches `EWB-Lock-Adapter/abi/EWBLicenceBridge.json` byte for
  byte (41 entries), so the ABI audit below is complete; the source audit is
  still outstanding.
* **The ABI shows what the bridge is and is not.** It holds trademark
  constants (`TRADEMARK_NUMBER/CLASS/OWNER/FILED/REGISTERED/EXPIRY`), four
  document anchors, one declaration string, a royalty ledger and an owner. It
  has **no function** that references a deed ID, the WhaleVault, minting-right
  token IDs 761/871, ERC-6551 accounts, the Delta vault or Aave. Its link to
  the deed is documentary only.
* `makeDeclaration(string declaration)`: nonpayable, takes one free-text
  string; emits `DeclarationMade(declaration, timestamp)` and the ABI exposes
  `legalDeclaration()`, `declarationMade()` and `declarationTimestamp()`. The
  ABI cannot show whether a second call overwrites the first, whether it
  reverts once `declarationMade` is true, or who is allowed to call it — no
  access-control modifier appears in the ABI.
* `anchorSPVAgreement(string ipfsHash)` (with `anchorCertificate`,
  `anchorLegalOpinion`, `anchorLicenceAgreement`): each stores a string IPFS
  hash and sets a boolean, emitting `DocumentAnchored(docType, ipfsHash,
  timestamp)`. No overwrite guard and no access control are visible; if the
  source overwrites, a second caller could replace an anchored document while
  the boolean still reads true.
* `getBridgeStatus()` returns `(certAnchored, licenceAnch, legalOpinionAnch,
  spvAgreementAnch, declarationSet, active, royaltiesTotal, daysUntilExpiry)`.
  `daysUntilExpiry` is derived from the compiled-in `TRADEMARK_EXPIRY`; if the
  subtraction is checked and the expiry has passed, this call could revert —
  to confirm in source.
* `activateBridge()` sets `bridgeActive` true and emits `BridgeActivated`; the
  ABI has **no deactivate** — activation is one-way.
* `receiveRoyalty(address token, uint256 amount, string licenceRef)`: the ABI
  takes any token address and amount and records `RoyaltyReceived(payer,
  amount, licence)` plus a `royaltyHistory` entry, routing to the constant
  `SPV_TREASURY` (`RoyaltyRouted`). The ABI cannot show whether it pulls with
  `transferFrom(msg.sender, …)` (a drain on any approver — L-01) or expects
  tokens already sent; this is the main source question still open.
* `transferOwnership(address newOwner)`: single-step, no accept step, no
  renounce in the ABI.
* **Verdict: not verified — source outstanding.** ABI audit complete; the five
  source questions are: access control on the declaration/anchors/activation,
  overwrite behaviour, `receiveRoyalty` pull semantics, checked vs unchecked
  `daysUntilRenewal`, and whether `owner` is fixed at construction.

### `executeTransferToDeed` — source read (Sourcify exact match, matchId 51286011)

Source: `contracts/vault/VaultEmergency.sol` of the verified
`EWBDeltaNeutralVault` `0x173ee583c3263fBe41ac08B25484E9798102C12D`.

* Guard: `onlyEmergency` = `msg.sender == safeMultisig || msg.sender == coldWallet`.
* Requires `exitState == EXIT_IN_PROGRESS` and `exitStage == 3` (stage 1
  withdraws wstETH from Aave, stage 2 unwraps to stETH).
* Transfers the vault's **stETH** balance to **`safeMultisig`** (not to an
  ERC-6551 account, not to a deed wallet), sets `exitRecovered = stBal`,
  `totalDeployed = 0`, `exitStage = 4`, `exitState = EXIT_COMPLETE`.
* It reads **no** deed, no `deedId`, no `EWBMintingRightsAuthority`, no
  `EWBWhaleVault`, no token ID 761/871. "ToDeed" is a label, not a link: the
  only "deed" it pays is the Safe multisig wallet.
* Related getters: `getExitStatus()` returns `(state, stage, startedAt,
  recovered, timedOut, aaveIsPaused, lidoAlert)`; `totalDeployed` is the ETH
  principal supplied by the Safe into wstETH on Aave; `coldWallet` is a
  storage address set in the constructor (not immutable; no setter in source).

## The seven checklist items

| # | Item | Status | Evidence |
| --- | --- | --- | --- |
| 0 | Trademark Bridge | **Not verified** | ABI complete (matches the supplied 41-entry ABI); no Solidity source, no deployment address. `makeDeclaration` and the anchors take strings and set booleans; the bridge names no deed, WhaleVault, token ID, ERC-6551 or Aave contract. Source outstanding for access control, overwrite and `receiveRoyalty` pull semantics. |
| 1 | Whale Vault — rights 761/871, lock, tier, 730-day | **Not verified** | V1 `0x7048…07529`: `lockCount` 0, `tiersLocked` **true**, `totalLockedFaceETH` 0 → cannot tier or lock 761/871. V2 clone `0x7B9f…9A08` (no verified source): `lockCount` 2, `totalLockedFaceETH` 630 ETH (the 636/640 records), `tiersLocked` false, `tokenTiers(761)` = **tier 3 assigned**, `tokenTiers(871)` = tier 3 assigned, `isMintingRightLocked` **false** for both, `tokenIdToLockId` **0** for both. No lock over 761/871 exists on either; tier 3 also differs from the Epic tier 0 the deed was described under. New `EWBUnmintedRightsVault` is source-ready but not deployed. |
| 2 | Deed authority | **Not verified** | `EWBMintingRightsAuthority` not deployed (predicted `0x70878369…8E0D3` has 0 code). Deed ID prepared: `0x0f33fe08…24af`. Ballet is sole signer by amended source; no deployed address, so security binding unproven. |
| 3 | Delta Neutral Vault | **Source verified, link absent** | `0x173e…C12D` exact match (matchId 51286011). Live: `totalDeployed` 0, aWSTETH 0, accrued yield 0, `getExitStatus` = state 0 / stage 0 / startedAt 0 / recovered 0, `safeMultisig` = Ballet `0xc82A…46cf`, `coldWallet` = Ballet, `revenueRouter` `0xC810…8c80`, `maxDeployment` 6,391 ETH, `targetHealthFactor` 2.0, `shortNotional` 0, `hedgeAttestor` zero address. `executeTransferToDeed` pays `safeMultisig` (Ballet) and reads no deed. |
| 4 | Credit Bridge | **Source gate added; not deployed** | `EWBCreditBridge` (EWBWhaleVaultV2) not deployed. Source: lender = `fundingAddress`; LTV 3,000 bps; per-lock cap; term 365 days; no fees/interest; recognises a lock via `vault.getLock` plus the tiered oracle floor/ETH-USD. It now carries the deed gate: `setDeedAuthority` (one-time, vault-matched) and `_requireDeed(lockId)` in `finance` via `enforced(now)` and `enforcedFor(lockId, now)`. The authority's `release()` checks USDC principal through `outstandingByLock` fail-closed. Neither is deployed. The older deployed `0xb414…BA57` is ETH-only and has no USDC drawdown. |
| 5 | Aave V3 position | **Read: empty** | At block 26,744,031, for Ballet, Delta vault and Minting vault: collateral **$0**, debt **$0**, available borrows **$0**, liquidity threshold 0, LTV 0, health factor max (no debt), aWETH **0**, WETH variable debt **0**; Delta's aWSTETH **0**. WETH debt-token `borrowAllowance` = **0** for ballet→mint, delta→mint, delta→ballet, ballet→delta. |
| 6 | Settlement (Ballet as recipient) | **Partly** | Delta's `executeTransferToDeed` pays stETH to `safeMultisig` = Ballet. The credit bridge pays `borrower` passed by the owner at `finance(...)`; it does not pin Ballet, and the authority does not record a beneficiary. Nothing on chain guarantees loan proceeds go to Ballet. |

## Blocker

The deed is not recognised by any funded lending position:

1. no lock over 761/871 exists on a verified vault (V1 frozen, V2 clone
   unlocked but unverified, new vault undeployed);
2. the deed authority and the credit bridge are undeployed;
3. the credit bridge is still undeployed; at source it now requires the deed
   authority's enforced, lock-bound deed before any USDC draw,
   but this is not yet on chain;
4. every Aave account involved reads 0 collateral, 0 debt, 0 available and 0
   delegation: the declared 630 ETH is neither supplied nor deposited, and the
   Delta vault's own stETH position is empty (`totalDeployed` 0).

Financial HOLD remains active until the funded position and the deed link are
verified on chain.
