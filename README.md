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
