# EWB deed connection audit — Trademark Bridge → minting rights → Delta Neutral Vault → Aave

Read-only audit. Live reads at Ethereum Mainnet block **26,744,031**
(2026-12-30). Financial activation HOLD. Nothing signed or sent.
Checklist status: **0 of 7 fully verified**.

## Priority: source of `makeDeclaration` and `executeTransferToDeed`

### `makeDeclaration` — source NOT available

* No Solidity source for the Trademark / Licence bridge exists in the
  repositories on this device (`EWB-Lock-Adapter` holds only
  `abi/EWBLicenceBridge.json` and `abi/combined.json`) and the contract is not
  deployed, so Sourcify has nothing. Only the ABI can be audited today.
* What the ABI shows: `makeDeclaration(string declaration)`,
  `anchorSPVAgreement(string ipfsHash)`, `getBridgeStatus()` returning
  `(certAnchored, licenceAnch, legalOpinionAnch, spvAgreementAnch,
  declarationSet, active, royaltiesTotal, …)`, plus `transferOwnership`
  (single-step) and no visible access control on the anchor functions
  (`docs/EWB-Code-Review.md` L-04, L-06, L-07).
* **Verdict: not verified — source outstanding.** The ABI alone cannot prove
  who may call `makeDeclaration`, whether an anchor can be overwritten, or what
  `declarationSet` means. No address exists on Mainnet for this contract.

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
| 0 | Trademark Bridge | **Not verified** | No source, no deployment address; ABI only (`makeDeclaration`, `anchorSPVAgreement`, `getBridgeStatus`, `owner` all present). Priority source audit blocked. |
| 1 | Whale Vault — rights 761/871, lock, tier, 730-day | **Not verified** | V1 `0x7048…07529`: `lockCount` 0, `tiersLocked` **true**, `totalLockedFaceETH` 0 → cannot tier or lock 761/871. V2 clone `0x7B9f…9A08` (no verified source): `lockCount` 2, `totalLockedFaceETH` 630 ETH (the 636/640 records), `tiersLocked` false, `tokenTiers(761)` = **tier 3 assigned**, `tokenTiers(871)` = tier 3 assigned, `isMintingRightLocked` **false** for both, `tokenIdToLockId` **0** for both. No lock over 761/871 exists on either; tier 3 also differs from the Epic tier 0 the deed was described under. New `EWBUnmintedRightsVault` is source-ready but not deployed. |
| 2 | Deed authority | **Not verified** | `EWBMintingRightsAuthority` not deployed (predicted `0x70878369…8E0D3` has 0 code). Deed ID prepared: `0x0f33fe08…24af`. Ballet is sole signer by amended source; no deployed address, so security binding unproven. |
| 3 | Delta Neutral Vault | **Source verified, link absent** | `0x173e…C12D` exact match (matchId 51286011). Live: `totalDeployed` 0, aWSTETH 0, accrued yield 0, `getExitStatus` = state 0 / stage 0 / startedAt 0 / recovered 0, `safeMultisig` = Ballet `0xc82A…46cf`, `coldWallet` = Ballet, `revenueRouter` `0xC810…8c80`, `maxDeployment` 6,391 ETH, `targetHealthFactor` 2.0, `shortNotional` 0, `hedgeAttestor` zero address. `executeTransferToDeed` pays `safeMultisig` (Ballet) and reads no deed. |
| 4 | Credit Bridge | **Not verified** | `EWBCreditBridge` (EWBWhaleVaultV2) not deployed. Source: lender = `fundingAddress`; LTV 3,000 bps; per-lock cap; term 365 days; no fees/interest; recognises a lock via `vault.getLock` plus the tiered oracle floor/ETH-USD; **never reads the deed authority or a deed ID**. The older deployed `0xb414…BA57` is ETH-only and has no USDC drawdown. |
| 5 | Aave V3 position | **Read: empty** | At block 26,744,031, for Ballet, Delta vault and Minting vault: collateral **$0**, debt **$0**, available borrows **$0**, liquidity threshold 0, LTV 0, health factor max (no debt), aWETH **0**, WETH variable debt **0**; Delta's aWSTETH **0**. WETH debt-token `borrowAllowance` = **0** for ballet→mint, delta→mint, delta→ballet, ballet→delta. |
| 6 | Settlement (Ballet as recipient) | **Partly** | Delta's `executeTransferToDeed` pays stETH to `safeMultisig` = Ballet. The credit bridge pays `borrower` passed by the owner at `finance(...)`; it does not pin Ballet, and the authority does not record a beneficiary. Nothing on chain guarantees loan proceeds go to Ballet. |

## Blocker

The deed is not recognised by any funded lending position:

1. no lock over 761/871 exists on a verified vault (V1 frozen, V2 clone
   unlocked but unverified, new vault undeployed);
2. the deed authority and the credit bridge are undeployed;
3. the credit bridge, when deployed, checks the vault lock and oracle only —
   not the deed authority — so "deed recognition" is a lock-record check;
4. every Aave account involved reads 0 collateral, 0 debt, 0 available and 0
   delegation: the declared 630 ETH is neither supplied nor deposited, and the
   Delta vault's own stETH position is empty (`totalDeployed` 0).

Financial HOLD remains active until the funded position and the deed link are
verified on chain.
