# The selector table: all 52 external entries in the deployed code

Read from the runtime bytecode at `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08`,
from its own dispatcher. 52 entries, ascending. Every unresolved entry was asked
of 4byte on 2026-12-14 and returned no result: **16 are named, 36 unresolved**.

| # | Selector | Signature | Source |
| --- | --- | --- | --- |
| 1 | `0x01be48e3` | unresolved — 4byte returned none | — |
| 2 | `0x03d89152` | unresolved — 4byte returned none | — |
| 3 | `0x04e1571f` | unresolved — 4byte returned none | — |
| 4 | `0x23a14d35` | unresolved — 4byte returned none | — |
| 5 | `0x23ee593d` | unresolved — 4byte returned none | — |
| 6 | `0x2799657d` | `MAX_PAUSE_DURATION()` | 4byte id 1199213 (2026-03-10) |
| 7 | `0x2c0f7ddb` | unresolved — 4byte returned none | — |
| 8 | `0x2e55d0f2` | `pausedAt()` | 4byte id 1031906 (2023-03-24) |
| 9 | `0x34a43edf` | unresolved — 4byte returned none | — |
| 10 | `0x362a5379` | unresolved — 4byte returned none | — |
| 11 | `0x3f4ba83a` | `unpause()` | OpenZeppelin Pausable |
| 12 | `0x4cbc311e` | `setTokenTiers(uint256[],uint8[])` | this project's audit |
| 13 | `0x59bc7d28` | unresolved — 4byte returned none | — |
| 14 | `0x5bfd809a` | unresolved — 4byte returned none | — |
| 15 | `0x5c975abb` | `paused()` | OpenZeppelin Pausable |
| 16 | `0x5ff13a4a` | unresolved — 4byte returned none | — |
| 17 | `0x63ee75fd` | unresolved — 4byte returned none | — |
| 18 | `0x6539a5a6` | unresolved — 4byte returned none | — |
| 19 | `0x7adbf973` | `setOracle(address)` | 4byte id 6636 (2017-05-08) |
| 20 | `0x7dc0d1d0` | `oracle()` | 4byte id 8035 (2017-11-02) |
| 21 | `0x818f2e42` | `tokenTiers(uint256)` | 4byte id 503476 (2022-03-03) |
| 22 | `0x8456cb59` | `pause()` | OpenZeppelin Pausable |
| 23 | `0x8da5cb5b` | `owner()` | OpenZeppelin Ownable |
| 24 | `0x905a5071` | unresolved — 4byte returned none | — |
| 25 | `0x9828e118` | `lockTiers()` | this project's audit |
| 26 | `0x99d9530a` | unresolved — 4byte returned none | — |
| 27 | `0x9b10b6f5` | `lockCount()` | 4byte id 1033153 (2023-03-24) |
| 28 | `0x9ede276f` | unresolved — 4byte returned none | — |
| 29 | `0xa59aa5a6` | unresolved — 4byte returned none | — |
| 30 | `0xa6cd5f88` | unresolved — 4byte returned none | — |
| 31 | `0xa7311bd0` | unresolved — 4byte returned none | — |
| 32 | `0xaaf5eb68` | `PRECISION()` | 4byte id 102857 (2018-09-14) |
| 33 | `0xabeeb636` | unresolved — 4byte returned none | — |
| 34 | `0xb1ee925d` | unresolved — 4byte returned none | — |
| 35 | `0xb2237efd` | unresolved — 4byte returned none | — |
| 36 | `0xb4e6e17f` | unresolved — 4byte returned none | — |
| 37 | `0xb89fccb4` | unresolved — 4byte returned none | — |
| 38 | `0xba650fca` | unresolved — 4byte returned none | — |
| 39 | `0xbd81a6bd` | unresolved — 4byte returned none | — |
| 40 | `0xd56d0faa` | `unlockMintingRights(uint256)` | this project's audit |
| 41 | `0xd68f4dd1` | `getLock(uint256)` | 4byte id 192196 (2021-07-07) |
| 42 | `0xd981bc8b` | unresolved — 4byte returned none | — |
| 43 | `0xd98814fd` | unresolved — 4byte returned none | — |
| 44 | `0xe073fda1` | unresolved — 4byte returned none | — |
| 45 | `0xe4252d0f` | unresolved — 4byte returned none | — |
| 46 | `0xe87d55fa` | `lockMintingRights(uint256[],string,uint256)` | this project's audit |
| 47 | `0xedc42224` | unresolved — 4byte returned none | — |
| 48 | `0xf113c15a` | unresolved — 4byte returned none | — |
| 49 | `0xf6342e3a` | unresolved — 4byte returned none | — |
| 50 | `0xf6933fe4` | unresolved — 4byte returned none | — |
| 51 | `0xfbba1e57` | unresolved — 4byte returned none | — |
| 52 | `0xffb48ba0` | unresolved — 4byte returned none | — |

## What the table settles

- **16 are named; 36 are not.** A selector 4byte does not know stays unknown; it
  does not become a stub name.
- **No `transferOwnership(address)`** (`0xf2fde38b` is absent) and no
  `implementation()` (`0x5c60da1b` is absent).
- **Pause is six reads, not two**: `pause()`, `unpause()`, `paused()`,
  `pausedAt()`, `MAX_PAUSE_DURATION()` and `PRECISION()`. A pause schedule with
  a maximum, a timestamp and a precision — the two-function model does not cover it.
- **`setOracle(address)` is confirmed** (`0x7adbf973`), and the tier reads are
  three: `setTokenTiers`, `tokenTiers(uint256)`, `lockTiers()`; `lockCount()`
  joins the lock reads with `getLock(uint256)`.
- **A selector carries no return type.** `pausedAt()`, `MAX_PAUSE_DURATION()` and
  `PRECISION()` are named by 4byte; their mutability and return types are
  placeholders in the interface until read from the code's own return paths.

## What is left

36 selectors. Each is one lookup on another directory (Dedaub, Bloxy, or the
project's own source), and only a signature confirmed by a second source is added
here; until then, it stays unknown. A source that compiles to the deployed code
would name all 52 at once, and that is the route still worth the most.
