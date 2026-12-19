# EWBWhaleVaultV2 — interface specification and reconstruction

Started empty, on purpose: this repository is the place for the
`EWBWhaleVaultV2` interface specification and the reconstruction of its source.
No figure below is invented, and nothing here claims a bytecode match.

## 1. The addresses, as this project records them

| Contract | Address | Verified source |
| --- | --- | --- |
| `EWBWhaleVault` (the interface to match) | `0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529` | Sourcify matchId **51382923** |
| `EWBWhaleVaultV2` (the target) | `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08` | **unverified** on Sourcify and Etherscan |
| `EWBMintingRightsVault` (the delegatee) | `0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D` | Sourcify matchId **47187606** |

`abi/EWBWhaleVault.json` is the ABI as Sourcify returned it for
`0x7048fDfA11f70B7f4cD08ba5e8F7F299DCB07529`: a constructor taking
`_oracle`, errors, and events. It is the **interface specification**, not the
target's own code.

## 2. What the ABI names

| Kind | Entries |
| --- | --- |
| constructor | `constructor(address _oracle)` |
| errors | `ExpiryInPast`, `LockNotActive`, `NotOwner`, `OnlyDeltaNeutralVault`, `TierNotAssigned(uint256)`, `TiersAlreadyLocked`, `TokenIdAlreadyLocked(uint256)` |
| events | `CreditBridgeCallFailed(uint256,string)`, `CreditBridgeSet(address)`, `LockRevalued(uint256,uint256,uint256,uint256,uint256)`, `MintingRightsLocked(...)` |

## 3. Status, and the two limits

| Task | Status |
| --- | --- |
| ABI captured | **in this repository**, `abi/EWBWhaleVault.json` (the verified `0x7048…` interface) |
| interface reconstruction | **not yet** — the ABI is the start, and the two getters below have to be fixed first |
| original Solidity logic | **not done** — it needs the deployed bytecode, which is not read here and is not in this repository |
| GitHub publication | this repository, under `lmay05949-ops` |
| Etherscan verification | **not claimed** — it needs the exact compiler and metadata, and no match exists yet |
| the 630 ETH face | **an ETH-denominated recorded face value** supported by locked minting rights, not ETH deposited or held, and not cash collateral, ETH reserves or funds available to Circle — `MINTING-RIGHTS-FACE.md` |
| risk split | Part A, minting-rights control and USDC credit, in four release-blocking tiers with fixes, acceptance criteria and the recommended release sequence, kept apart from Part B, the separate ERC-6551 ETH ring-fence — `IMPACT-ASSESSMENT-MINTING-RIGHTS-VS-RINGFENCE.md` |
| ecosystem bytecode audit | every repository: no compiled bytecode is held; the deployed bytecodes are recorded by address; no pre-2021 grant, valuation or bail-out is on record, and nothing is battle tested — `ECOSYSTEM-BYTECODE-AUDIT.md` |
| the whole system | debt-backed by design, with no debt open yet: unencumbered is zero debt, not an absent protocol. The debt contract is the protocol's own `EWBLendPool`, a prototype not yet deployed; the only debt in the record is Aave's own, on no EWB account — `WHOLE-SYSTEM-END-TO-END.md` |
| leverage and the floor | leverage is the credit line drawn against the floor-priced recorded face, not ETH held: 630 ETH face at 3,000 bps gives 189 WETH of credit, capped by the 1.5 floor at 105.84 ETH of debt; there is no floor trader in the record — `ECOSYSTEM-LEVERAGE-AND-FLOOR.md` |
| the `onBehalfOf` mismatch | the 30% line is a designed maximum, not established usable credit: at block `26666285` all six recorded `borrowAllowance` rows read 0, the deployed `borrowUSDC` passes `onBehalfOf = address(this)`, and a delegated draw needs `borrow(USDC, amount, 2, 0, account)` sent by the delegatee; the reserve's variable debt token is confirmed as `0x72e95b8931767c79ba4eee721354d6e99a61d004` — `ONBEHALFOF-AND-CREDIT-AUDIT-FIX.md` §5 |
| who owns the debt (selected route) | one architecture: the **ERC-6551 account** is the delegator and owns the Aave debt, holds the WETH collateral and is `onBehalfOf`; the delegatee executes `borrow` and receives the USDC. The source prototype `EWBDrawdownDelegatee` implements `borrowFor`/`repayFor` and passes Mainnet-fork tests (borrow, repayment, zero allowance, no collateral, health floor) but is **not deployed**; the older `EWBDrawdownVault` prototype is also undeployed — `AAVE-6551-PATH.md`, `DELEGATED-BORROW-ARCHITECTURE.md`, `FIX-6551.md` |
| ERC-6551 / ring-fence remediation | `withdrawLock` and `release` now pay the lock's ERC-6551 account, not the holder's EOA; `release` pays out in the same call; `seize` settles to an owner-configured `seizureRecipient`; `accountedETH` keeps forced ETH out of payouts; the holder is stored at lock; tests in `test/EWB6551.t.sol` and `test/EWBDrawdownDelegatee.t.sol` (14 tests, fork tests included) — `FIX-6551.md` |
| the implementation address | **not deployed**: `contracts/EWBTokenBoundAccount.sol` is source only, so no implementation address, account address or bytecode verification is recorded yet — `ERC6551-PREPARE.md` step 0, `FIX-6551.md` |

## 4. Two findings against the reconstruction as it stands

**1. The ABI in this project does not expose an upgrade path.** The user's note
says "the ABI also exposes `implementation()` and `setImplementation()`", which
would mean the upgradeability must be investigated and not assumed away. The ABI in
`abi/EWBWhaleVault.json`, as Sourcify returns it for `0x7048…`, contains
**neither name** — a grep of the file finds no `implementation` at all. So one of
the two is true, and it has to be settled before the reconstruction says anything
about upgradeability:

- the ABI supplied in the conversation is a different ABI, and belongs in this
  repository as a separate file, with the address it was read at; or
- the target is a proxy, and its implementation address has to be read from it
  directly (a `cast call`, read-only) before the interface is reconstructed.

Until one of those is answered, upgradeability is **unverified**, not "non-upgradeable".

**2. No deployed bytecode has been recovered, so no logic can be reconstructed
from it.** The reconstruction needs the deployed code at the target, and this
repository holds no copy of it. Reading it is one `cast code` (read-only), and a
bytecode-matched source needs the exact compiler version and settings with it —
which cannot be guessed from an ABI.

## 5. What would make the reconstruction genuine

1. **the ABI the user supplied**, committed here with the address, chain and block
   it was read at — and the `implementation` / `setImplementation` question
   settled against it;
2. **the deployed bytecode** at the target, read with `cast code`, and its hash
   recorded;
3. **the implementation address**, if the code is a proxy, read with `cast call`
   and recorded;
4. **the compiler version and metadata hash**, only once 2 and 3 exist;
5. **a source that compiles to the same bytecode** — and a verification only
   after that, never before.

Nothing here is signed, deployed, or verified. What this repository records is the
interface, the addresses, and what remains unproven.


## 6. The deployment, read 2026-12-14 (Blockscout, read-only)

| Read | Value |
| --- | --- |
| deployment transaction | `0x776af335bc7ffedc3892af2300fb14c78eb141790969314db0a07e07f90dc0bd` |
| creator | `0x77a974007F5cC9fBae2ef9BF8574BefCEA902ecC` |
| creation status | success |
| `is_verified` | **false** |
| `implementations` / `proxy_type` | **[]** / **null** |
| balance | 0, at block `26604433` |

Two things the bytecode itself answers:

- **The constructor argument is the EWB oracle.** The creation bytecode ends
  `…006000000000000000000000005a82a37899219f58cbd21d7f1873554eb5a21bee`, which
  decodes to `0x5A82A37899219f58cBd21D7F1873554eb5A21bEe` — the floor oracle, and
  that is the `constructor(address _oracle)` this ABI names. The creation code also
  embeds `0xc82a59594560a3010f336ebe2e9cc4794dcd46cf` (the Ballet wallet).
- **The compiler, read from the CBOR metadata tail:** solc **0.8.19** (`0x000813`),
  metadata hash `0x4d6e9ed0409c7798d0ee2c78eb3a9eec0b2e324dfdb9da3cf34109a6dd5987f7`.
  The same metadata hash is what `docs/EWB-Vault2-Etherscan-Verification.md` in
  `EWB-Lock-Adapter` records from the published bytecode.

## 7. The upgradeability question, settled against the code

**Not a proxy, as deployed.** Three reads agree:

- Blockscout: `implementations: []`, `proxy_type: null`;
- the dispatcher has **no `implementation()` selector** — `0x5c60da1b` does not
  appear anywhere in the runtime code;
- the reads that do answer are the vault's own: `oracle()` `0x7dc0d1d0`, `owner()`
  `0x8da5cb5b`, `paused()` `0x5c975abb`, `pause()` `0x8456cb59`, `unpause()`
  `0x3f4ba83a`, `getLock(uint256)` `0xd68f4dd1`, `setTokenTiers` `0x4cbc311e`,
  `lockTiers` `0x9828e118`, `lockMintingRights` `0xe87d55fa`,
  `unlockMintingRights` `0xd56d0faa`.

So the ABI in the conversation that names `implementation()` and
`setImplementation()` is **not this contract's** — the deployed EWBWhaleVaultV2 has no
upgrade path and calls itself the oracle's owner. One caveat, stated not hidden:
`"proxy_type": null` on Blockscout is Blockscout's own inference, and the selector
absence is the harder fact.

See `VERIFICATION.md` for what this means for an Etherscan verification.
