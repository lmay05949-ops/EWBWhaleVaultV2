# Deed-only deployment manifest — updated

Deed activation only; separate from financing. Declared 630 ETH; authorized
borrowing **0 WETH**; Financial HOLD active. Nothing signed or broadcast.
Machine-readable: `deploy/deed-only-deployment-manifest.json` and
`deploy/deed-only-unsigned-txs.json`.

## What changed

* **Compatible WhaleVault resolved:** new `contracts/EWBUnmintedRightsVault.sol`
  — deployable by Ballet, owned by Ballet, locks exactly the unminted rights
  761 and 871 with a fixed 630 ETH face (315 ETH per right) and a 730-day
  minimum term. It touches no existing vault and no frozen tier, and it never
  reads `ownerOf` for ownership — only the collection's exact "nonexistent
  token" revert proves the right is unminted. `tokenIdToLockId` is written once
  and never cleared, so no right can be pledged twice. Unlock needs the expiry
  and the wired authority to be released (its release already requires zero
  debt).
* **Deed ID generated:** `0x0f33fe0857a45ce51343d69f5d8e7f91cf598bf3218722ff56fd2f2937eb24af`
  = `keccak256(abi.encode(keccak256("EWB_MINTING_RIGHTS_DEED_V1"), 1, controller,
  0x0c06…e3A4, 761, 871, 315e18, 630e18, 63072000, 20e18))`.
* **Hashes (EWBWhaleVaultV2 source at `efca6b1`, recorded by
  `deed-runtime-hashes` at `6c1da43`):**
  `EWBUnmintedDeedAccount` creation 6176 B `c4088e7e…5ded`, runtime 6144 B
  `0d477c83…0544`; `EWBMintingRightsAuthority` creation 17344 B `6336d2cb…d525`,
  runtime 16806 B `1b38a924…9ec7` (recomputed after the release fix, the
  recorder-swap USDC continuity guard and the pre-draw facility cap raise);
  `EWBUnmintedRightsVault` creation 5444 B
  `e371220f…79a5`, runtime 5231 B `ec07a901…3fce` (recomputed after adding
  `paused()`, always false, for the handshake vault interface). The vault hash moved with
  `tokenTiers()` for the deed rights and `calculateFaceValue()` for the
  bridge's tiered valuation path; the authority hash moved with reading the
  floor from the vault oracle (fresh tiered `EWBFloorOracleFresh` 315/22).
  `deploy/deed-runtime-hashes.json` also records the immutable byte ranges
  each deployment fills (`immutableReferences`), so on-chain runtime checks
  mask those slots before comparing with the template hash.
  `scripts/verify-deed-hashes.py` recomputes the sha256 from the committed
  `.hex` files and fails on any disagreement with the manifest.
* **Unsigned Ballet transactions prepared** (`deploy/deed-only-unsigned-txs.json`),
  predicted at Ballet nonce 715 (latest = pending = 715 at block 26,747,136;
  the nonce-714 draft is superseded): implementation `0xcDB004aE…9c7f`, vault
  `0x70878369…8eD3`, authority `0xA4a8080A…fd85`, accounts `0x108d7859…60e3`
  and `0xc05eb2a3…9c8e`. Token IDs are decimal: #761 = `0x2f9`, #871 = `0x367`
  (hex `0x761` is decimal 1889, a different token). Calldata is given for every
  call except `lockDeedRights`, whose `expiresAt` is chosen at signing
  (≥ now + 730 days, with a small margin).

## Dependency order (15 steps, all sent by Ballet, value 0)

1. CREATE `EWBUnmintedDeedAccount()`
2. CREATE `EWBUnmintedRightsVault(oracle 0x5a82…1bEe)`
3. CREATE `EWBMintingRightsAuthority(implementation, vault)`
4. Registry `createAccount(impl, 0, 1, 0x0c06…e3A4, 761)`
5. Registry `createAccount(impl, 0, 1, 0x0c06…e3A4, 871)`
6. Authority `setImplementationApproval(impl, true)`
7. Authority `setAuthority(761)`
8. Authority `setAuthority(871)`
9. Account 761 `configureDeedRole(authority, Ballet)`
10. Account 871 `configureDeedRole(authority, Ballet)`
11. Vault `setDeedAuthority(authority)`
12. Vault `lockDeedRights([761,871], purpose, expiresAt)`
13. Authority `approveDeedByController(deedId, 761)`
14. Authority `approveDeedByController(deedId, 871)`
15. Authority `bindLock(1, deedId)`

Then read back `enforced(now)`, `lockState()`, `deedStatus(761/871)`,
`vault.getLock(1)`.

## Release without a recorder (deed-only)

The 15-step deed-only sequence wires no facility recorder. `EWBMintingRightsAuthority.release()`
now treats `recorder == address(0)` as deed-only mode: with zero WETH debt
(`provider == address(0)`), `drawnWeth == 0` and expiry reached, release
succeeds, after which `EWBUnmintedRightsVault.unlockDeedRights()` can unlock the
rights. A configured recorder still fails closed on a revert, short answer or
outstanding USDC. `replaceRecorder()` allows Ballet to replace an unused
recorder while `drawnWeth == 0`; after the first recorded draw it is fixed.

## Valuation and minting-rights caveats

* The declared face is 315 ETH per right / 630 ETH combined; the live oracle
  floor is read separately (4.29 ETH at block 26,747,627) and is not a 315 ETH
  valuation. `bindLock()` only requires a nonzero floor.
* The deed relies on #761 and #871 staying unminted (`enforced()` checks the
  collection's nonexistent-token revert). The collection's own mint paths are
  open (no mint hook or lock restriction in `ExposedWallsBanksy`); a third-party
  mint of either ID during the lock ends enforcement, and cross-vault pledge
  prevention outside the new vault is not enforced on chain.

## Still open

* Green Foundry CI on the final commit whose hashes are recorded.
* Independent approval of the exact commit and its hashes.
* Ballet's pending nonce must still be 715 at signing, or the predicted
  addresses and calldata must be regenerated.
* Credit bridge deed gate: see `EWB-Bridge-Deed-Gate-Certification.md` — green
  tests, fail-closed USDC release, exact lock binding; funding authorization and
  Escrow settlement compatibility still open
  (`EWB-Funding-Settlement-Separation.md`).
* Credit bridge / settlement beneficiary and the funded Aave position remain
  separate financing milestones.
