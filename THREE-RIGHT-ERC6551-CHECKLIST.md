# EWB Whale Vault — three-right ERC-6551 checklist (filled from read-only evidence)

2026-12-19. Read at block `26672361` on Ethereum Mainnet, read-only; no wallet
connected and nothing signed or sent. Unavailable reads are marked `Unavailable`,
never zero.

## 1. Ethereum NFT collection

- Contract: `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4` — Ethereum Mainnet.
- Verified source: `ExposedWallsBanksy`, Sourcify exact_match, matchId **1922727**,
  solc 0.8.4 (optimizer on); source recorded in
  `EWB-Lock-Adapter/docs/EWB-NFT-Contract-Source.txt`.
- Live reads at block `26672361`: owner `0xCbe253E5363C13bff96974BDA6fA0cc25D949696`;
  `paused()` **false**; `isPoolSet()` **true**; `tokenPoolCount()` **9,319**;
  `totalSupply()` **681**; `tokenPrice()` **0.1 ETH**; `whitelistTokensCount()` 72;
  `whitelistSales()` 0; `defaultSales()` 0; `merkleRoot()`
  `0x6ac0886b4fde6c805064c866abbc48d190deb5e8b19103bfdc5f0fa14520bc87`.
  Shareholders: `0x9e9b668F1c56B8662d1933727D4D22606FBe5974`,
  `0x04d59D5699E1B28161eA972fFD81a6705bFEB8A3`,
  `0x3C0EcBB13359F3Ae982853c0BEbd1747D97A3ca3`.
- Existing token IDs 636 and 640 are already minted and both `ownerOf` read
  `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`. They remain excluded from
  the three fresh rights.

## 2. Three fresh minting rights

| Right | Tier (vault id) | Face value |
| --- | --- | --- |
| Right 1 | SUPER_RARE (1) | 22 ETH |
| Right 2 | EPIC (0) | 315 ETH |
| Right 3 | EPIC (0) | 315 ETH |
| Total | | 652 ETH |

Unminted; no existing token IDs are required. **No fresh token ID can be chosen
by the collection contract.** `tokenPool` is private and not enumerable, and every
mint chooses a random token from the remaining 9,319 — see §5. The three fresh
IDs must be read from the actual `Mint` logs (or the owner's answer after minting),
and 636/640 must not be reused.

## 3. Vault contract

- **EWBWhaleVaultV1 deployed address:** `0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529`
  (the verified `EWBWhaleVault`; this is the older/verified vault, recorded as
  V1 here).
- **Verified source:** exact_match on Sourcify, matchId **51382923**, contract
  `EWBWhaleVault`, solc 0.8.19; source retrieved from Sourcify API v2 on
  2026-12-19. The separate `EWBWhaleVaultV1` GitHub repository was not found
  under the connected GitHub account; this is the verified on-chain source, not a
  repository link.
- Live at block `26672361`: `owner()` `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`;
  `oracle()` `0x5a82a37899219f58cBd21D7F1873554eb5A21bEe`; `lockCount()` **0**;
  `tiersLocked()` **true**; `totalLockedFaceETH()` **0**;
  `creditBridge()` and `deltaVault()` both
  `0x6EF4276FC86d0Bf3DCC0321eeA18fbe6400e9D41`.
- Because `tiersLocked()` is **true** and there are no locks, `setTokenTiers`
  will revert `TiersAlreadyLocked` for fresh IDs on `0x7048…`. A fresh verified
  vault deployment is required (or the unverified clone below, labelled as such).
- Unverified clone, not V1: `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08`
  (`lockCount()` 2; both locks list 636 and 640; `tiersLocked()` false;
  `creditBridge()` `0x4e66…`, `deltaVault()` zero). Source is unverified.

## 4. ERC-6551 configuration

- Canonical registry: `0x000000006551c19487814612e58FE06813775758`; code read
  571 bytes at block `26672361`.
- Account implementation: **recorded predicted** address
  `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC`, from deployment-wallet nonce
  685 with no constructor arguments. `eth_getCode` at block `26672361` is **0
  bytes — Not deployed**. The address changes if another transaction leaves the
  deployment wallet first.
- Account salt and chain: salt **zero**, chain ID **1** (canonical configuration,
  not yet used because no implementation or fresh accounts exist).
- The earlier predicted accounts for old token IDs 636 and 640 were
  `0x58Ab7d66c4d560570EB03C7eC252192CD91bEbeF` and
  `0xcd4f5D9879Cbc9ad4F7350Cc81BFE42b6033DC0A`; those are for 636/640 only,
  not the three fresh rights, and are not deployed.
- Fresh accounts cannot be derived until (a) the implementation is actually
  deployed and its address recorded and (b) the three fresh token IDs are known.

## 5. Minting enforcement — the collection does not enforce the vault

**Finding:** none of the collection mint functions checks `EWBWhaleVault`, a lock
or `isMintingRightLocked`. The verified source has three mint paths:

- `mint(bytes32[] _merkleProof, uint256 _mintAmount, uint256 _clientNumber)`
  — public payable, `onlyCompletedPool`, requires `!paused`, amount > 0,
  `msg.value == tokenPrice * amount`, and a random token from `tokenPool`; no
  vault call and no locked-token check.
- `airdropList(address[] _users, uint256 _clientNumber)` — `onlyOwner`; random
  token per address; no vault check.
- `airdropUser(address _user, uint256 _amount, uint256 _clientNumber)` —
  `onlyOwner`; random tokens; no vault check.
- `_random` uses `block.difficulty` (0 post-Merge), `block.timestamp`, a counter
  and `msg.sender`, and `_mint` pops a random index from `tokenPool`; there is no
  function to mint a chosen token ID.

Live state confirms the public route is open: `paused()` false, `isPoolSet()` true,
`tokenPoolCount()` 9,319, `tokenPrice()` 0.1 ETH, and the collection owner is
`0xCbe253E5363C13bff96974BDA6fA0cc25D949696`, **not** the 0xc82A vault admin.
So anyone can mint a locked token ID to themselves; locking the rights does not
reserve the collection mint, and the collection owner must pause it or use a
separate minter if lock-before-mint is required. Tiers and locks must be
completed for the **actual token IDs read after minting**, or a new/wrapped minting
path must be authorised.

## 6. Administration

- Administrator and emergency controller: `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`.
- That address is `BALLET_WALLET` and the verified vault's owner, so it can call
  the vault's owner-only `setTokenTiers`, `lockTiers`, `lockMintingRights`,
  `unlockMintingRights`, `revalueLock`, `pause`, `unpause`, `forceUnpause`,
  `setOracle`, `setCreditBridge` (one-time) and `setDeltaVault`.
- It is **not** the collection owner: collection `owner()` is
  `0xCbe253E5363C13bff96974BDA6fA0cc25D949696`, so `setPaused`, `setPrice`,
  `setWhitelist`, `airdropList`, `airdropUser` and `updateShareholder*` require
  the collection owner/shareholder, not 0xc82A.
- Vault 0x7048's `creditBridge` and `deltaVault` both point at
  `0x6EF4276FC86d0Bf3DCC0321eeA18fbe6400e9D41`; a fresh verified vault would
  need those set deliberately if used.

## 7. Backing — not yet verified

| Right | Required WETH | Requirement |
| --- | --- | --- |
| Right 1 | 22 WETH | Separate verified ERC-6551 account or dedicated escrow |
| Right 2 | 315 WETH | Separate verified ERC-6551 account or dedicated escrow |
| Right 3 | 315 WETH | Separate verified ERC-6551 account or dedicated escrow |

- Canonical WETH: `0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2` (1 WETH = 1 ETH
  redemption peg; not USDC).
- No implementation code exists yet (`0xCe3f…` has 0 bytes), so no fresh ERC-6551
  account has code and no WETH balance can be counted as backing yet. "Not deployed"
  is not zero backing. Each right must be funded and read independently after its
  account is deployed and its token ID is known; WETH must not be pooled or reused.
- WETH backing is not withdrawable ETH and is not USDC; WETH is redeemed only by
  `WETH.withdraw`, and no USDC is provided by this route.

## Completion condition

- [ ] Verify the deployed vault source and the intended fresh vault (address/source
      /owner/tiersLocked).
- [ ] Verify the three fresh token IDs and all three ERC-6551 accounts (not 636/640).
- [ ] Verify each account's WETH balance independently at a recorded block.
- [ ] Verify the collection mint path and any lock enforcement (currently none).
- [ ] Review the exact Etherscan interaction and signing instructions;
      `authorisation` remains **NOT GRANTED**.

No deployment, signing or transfer is authorised by this checklist.
