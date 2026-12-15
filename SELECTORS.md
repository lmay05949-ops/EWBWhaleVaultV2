# The selector table: all 52 external entries in the deployed code

Read from the runtime bytecode at `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08`,
from its own dispatcher. 52 entries, in the order the `PUSH4`/`DUP1`/`EQ` chain lists
them, ascending. No entry is guessed: the unnamed ones are **unresolved**, and are the
list to check against 4byte and the supplied ABI.

| # | Selector | Signature | Where it came from |
| --- | --- | --- | --- |
| 1 | `0x01be48e3` | unresolved | — |
| 2 | `0x03d89152` | unresolved | — |
| 3 | `0x04e1571f` | unresolved | — |
| 4 | `0x23a14d35` | unresolved | — |
| 5 | `0x23ee593d` | unresolved | — |
| 6 | `0x2799657d` | unresolved | — |
| 7 | `0x2c0f7ddb` | unresolved | — |
| 8 | `0x2e55d0f2` | unresolved | — |
| 9 | `0x34a43edf` | unresolved | — |
| 10 | `0x362a5379` | unresolved | — |
| 11 | `0x3f4ba83a` | `unpause()` | OpenZeppelin Pausable |
| 12 | `0x4cbc311e` | `setTokenTiers(uint256[],uint8[])` | this project's audit (`docs/EWB-636-640-Allocation-Audit.md`) |
| 13 | `0x59bc7d28` | unresolved | — |
| 14 | `0x5bfd809a` | unresolved | — |
| 15 | `0x5c975abb` | `paused()` | OpenZeppelin Pausable |
| 16 | `0x5ff13a4a` | unresolved | — |
| 17 | `0x63ee75fd` | unresolved | — |
| 18 | `0x6539a5a6` | unresolved | — |
| 19 | `0x7adbf973` | unresolved | — |
| 20 | `0x7dc0d1d0` | `oracle()` | 4byte (id 8035) |
| 21 | `0x818f2e42` | unresolved | — |
| 22 | `0x8456cb59` | `pause()` | OpenZeppelin Pausable |
| 23 | `0x8da5cb5b` | `owner()` | OpenZeppelin Ownable |
| 24 | `0x905a5071` | unresolved | — |
| 25 | `0x9828e118` | `lockTiers()` | this project's audit |
| 26 | `0x99d9530a` | unresolved | — |
| 27 | `0x9b10b6f5` | unresolved | — |
| 28 | `0x9ede276f` | unresolved | — |
| 29 | `0xa59aa5a6` | unresolved | — |
| 30 | `0xa6cd5f88` | unresolved | — |
| 31 | `0xa7311bd0` | unresolved | — |
| 32 | `0xaaf5eb68` | unresolved | — |
| 33 | `0xabeeb636` | unresolved | — |
| 34 | `0xb1ee925d` | unresolved | — |
| 35 | `0xb2237efd` | unresolved | — |
| 36 | `0xb4e6e17f` | unresolved | — |
| 37 | `0xb89fccb4` | unresolved | — |
| 38 | `0xba650fca` | unresolved | — |
| 39 | `0xbd81a6bd` | unresolved | — |
| 40 | `0xd56d0faa` | `unlockMintingRights(uint256)` | this project's audit |
| 41 | `0xd68f4dd1` | `getLock(uint256)` | 4byte (id 192196) |
| 42 | `0xd981bc8b` | unresolved | — |
| 43 | `0xd98814fd` | unresolved | — |
| 44 | `0xe073fda1` | unresolved | — |
| 45 | `0xe4252d0f` | unresolved | — |
| 46 | `0xe87d55fa` | `lockMintingRights(uint256[],string,uint256)` | this project's audit |
| 47 | `0xedc42224` | unresolved | — |
| 48 | `0xf113c15a` | unresolved | — |
| 49 | `0xf6342e3a` | unresolved | — |
| 50 | `0xf6933fe4` | unresolved | — |
| 51 | `0xfbba1e57` | unresolved | — |
| 52 | `0xffb48ba0` | unresolved | — |

## What the table settles

- **Ten are named; forty-two are not.** Nothing on the unresolved list is guessed in
  this repository.
- **No `transferOwnership(address)`** — `0xf2fde38b` is not in the dispatcher, and the
  runtime code returns a `PUSH20` constant for `owner()`.
- **No `implementation()`** — `0x5c60da1b` is not in the dispatcher.
- **Pause is two functions, not one setter**: `pause()` and `unpause()`, no
  `setPaused(bool)`.
- **The supplied ABI names a different error set** than the reconstruction submitted:
  the verified `0x7048…` interface has `NotOwner`, `TiersAlreadyLocked`,
  `TokenIdAlreadyLocked`, `TierNotAssigned`, `ExpiryInPast`, `LockNotActive`,
  `OnlyDeltaNeutralVault`; the reconstruction's `Unauthorized`, `InvalidAddress` and
  `ContractPaused` are invented and should not be kept beside it.

## How the remaining 42 are resolved

One lookup each, read-only, and either way it is a record:

```sh
curl -s "https://www.4byte.directory/api/v1/signatures/?hex_signature=0x01be48e3" | head -c 400
cast 4byte 0x01be48e3
```

A selector 4byte does not know stays **unknown**; it does not become a stub name.
Only a signature confirmed by two independent sources — 4byte and the original
source, or the creator `0x77a974…2ecC` — is written down as the function's name.
