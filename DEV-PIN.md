# Dev pin — locked values and ERC-6551 allocation

**Read only this page before answering. Do not introduce any other number,
address or token ID. Status: HOLD — nothing deployed, signed or sent.**

## Locked values (never change these)

| Item | Locked value |
| --- | --- |
| Right 1 | 22 ETH face, 22 WETH backing, tier 1 (SUPER_RARE) |
| Right 2 | 315 ETH face, 315 WETH backing, tier 0 (EPIC) |
| Right 3 | 315 ETH face, 315 WETH backing, tier 0 (EPIC) |
| Total | 652 ETH face, 652 WETH backing, held separately |
| Excluded token IDs | 636 and 640 (refused on-chain) |
| Administrator / owner / borrower | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| Collection | `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4` |
| ERC-6551 registry | `0x000000006551c19487814612e58FE06813775758` (salt 0, chain 1) |
| WETH | `0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2` (1 WETH = 1 ETH by `withdraw`, not USDC) |
| USDC | `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48` (6 decimals) |
| Chainlink ETH/USD feed | `0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419` (8 decimals) |
| Faces / floors | EPIC 315 ETH, SUPER_RARE 22 ETH, RARE 10 ETH, STANDARD 1 ETH; tiers 0–3 only |
| Deviation | ±5%, face-relative: 22 accepts 20.9–23.1; 315 accepts 299.25–330.75 |
| Vault limits | `TOTAL_CREDIT_ETH` 6,391; `MAX_LOCK_FACE_ETH` 700; `SNAPSHOT_MAX_DEV_BPS` 500 |

Existing verified Mainnet contracts — **context only, never substitutes for the
fresh four**:

- `EWBWhaleVault` `0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529` (Sourcify
  51382923): `tiersLocked()` true, `lockCount()` 0, `creditBridge()`
  `0x6EF4…9D41` — cannot take the three fresh tiers or hold WETH.
- `EWBCreditBridge` `0xb4145e014A8338531f136FE73ECFed0dd452BA57`:
  `whaleVault()` `0x2E4C…738D`, 0 ETH.
- Live oracle `0x5a82a37899219f58cBd21D7F1873554eb5A21bEe`: single floor
  4.29 ETH, no per-tier getters.
- Unverified clone `0x7B9f…9A08`: tiers unlocked, locks on 636/640.

## Fresh contracts and their state

Verified baseline: **`aa9c999`** — Forge 113/113 (job `156313290406`, fork
block 26673117), preflight 0 failures (job `156313290444`, block 26673116), and
a successful deployment dry run. **None of the four is deployed, no NFT is
minted, no account exists, no WETH is funded.** Predicted by the dry run
(nonce-dependent — predictions, not deployed): implementation
`0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC`, oracle
`0xFa12db4D7bB6b83e9B340FDE4a9A7281787a22D6`, vault
`0xD0f26c26D259F546F0366c4a413Dc377577B6288`, bridge
`0xb84F3d5255d7a6a4cC627672Fc3AeE7E05fB0C99`.

## Verified wallet tokens (read at block 26673284)

Preflight job `156324420200` (commit `71375af`), block **26673284**, timestamp
**1797790103**: tokens **4283, 5919, 6037, 6234** of the collection
`0x0c06…e3A4` all read `ownerOf = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`
(the administrator wallet); none is 636 or 640. Their `tokenURI` is
`gorilla-in-a-pink-mask.mypinata.cloud/ipfs/QmQ5mm…/ID.json`.

If the owner chooses to use them instead of minting, **no mint step is needed**:
pick three of them, assign one tier 1 (22 ETH) and two tier 0 (315 ETH) with
`setTokenTiers`, create each token's canonical ERC-6551 account, fund each
account with its own WETH (22 / 315 / 315), then `lockMintingRights` once per
token (three lock IDs, 652 face). The unused fourth token stays spare. This
replaces the "three fresh unminted rights" wording with "three verified
existing wallet tokens"; every other locked value and rule on this page is
unchanged. Which token gets which tier is the owner's choice; nothing is
assigned, created or locked until then.

## The ERC-6551 allocation — one account per actual minted token ID

A guessed token ID is never reserved, bound, locked, allocated or funded. For
each of the three rights, after its NFT is minted, in this exact order:

1. **Mint** from the collection `0x0c06…e3A4` to the administrator wallet and
   read the actual token IDs from `Mint` events; reject 636 and 640.
2. **Open the account** through the canonical registry:
   `createAccount(implementation, 0x0, 1, 0x0c06…e3A4, actualTokenId)`. The
   account address is derived from implementation + salt 0 + chain 1 +
   collection + token ID. Never choose an address by hand.
3. **Verify the account**: `account.code.length > 0` and `token()` returns
   `(1, 0x0c06…e3A4, actualTokenId)`; otherwise refuse.
4. **Fund its own WETH**: `WETH.balanceOf(account)` must be ≥ its own face
   (22 / 315 / 315); never pooled, never another account's balance, never
   guessed, never WETH held elsewhere.
5. **Bind + lock**: `vault.setTokenTiers([id1,id2,id3],[1,0,0])`, then
   `lockMintingRights([id], purpose, futureExpiry)` **once per token** → three
   lock IDs, total face 652 ETH. The vault refuses
   `AccountNotDeployed` / `AccountNotBound` / `BackingShort` otherwise.
6. **Verify** per right: three token IDs, three distinct account addresses,
   three separate WETH balances (22/315/315), three lock records, total 652.

| Right | Tier | Face | Its own WETH at its own account | Account |
| --- | --- | ---: | ---: | --- |
| 1 | 1 SUPER_RARE | 22 ETH | 22 WETH | predicted after deployment; set by `createAccount` for the actual ID |
| 2 | 0 EPIC | 315 ETH | 315 WETH | same rule |
| 3 | 0 EPIC | 315 ETH | 315 WETH | same rule |

Liquidation, if any, is held in that right's own account
(`liquidationRecipient` = the account); the vault moves no WETH.

## Financing — separate, after the locks and only if wired and funded

`EWBCreditBridge.finance(lockId, borrower, principalUsdc)` creates an on-chain
**USDC loan record** (`loanSummary`/`loanTerms`) and pulls USDC from the
configured `fundingAddress` via `transferFrom`. It mints **no ERC-20 debt
token**. Aave's USDC variable debt token
`0x72E95b8931767C79bA4EeE721354d6E99a61D004` belongs to a separate Aave
route and is not part of this bridge. Locking creates no USDC and moves no
WETH. Only after a full repay can the lock be unlocked; a second open loan on
the same lock reverts `LockAlreadyFinanced`.

## Two owner decisions still open (do not invent answers)

1. **Funding address** (`setFundingAddress`): not named. The administrator
   wallet is not assumed to be the USDC liquidity provider (it holds ~1.325
   USDC); it needs USDC and an `approve` to the bridge.
2. **Per-lock cap** (`setMaxPerLockUsdc`): the deploy script has no default;
   owner chooses 100,000 USDC (used in the CI dry run) or 200,000 USDC.
   LTV 3000 bps, term 365 days and max deviation 500 bps are the set values
   and are checked by the preflight against the approved expectations.
   The admin wallet is also short ~0.000394 ETH for the four creations
   (script dry run: 0.001631215293401597 ETH including configuration).

## Hard rules — repeat them, never drift from them

- HOLD: HOLD = no signing, no broadcast, no mint, no approval, no transfer, no
  funding without the owner's explicit approval.
- Never use `0x7048…` or `0xb414…` as if they were the fresh vault/bridge.
- Never treat the 652/630/315/22 face as ETH held, as USDC, or as a Circle
  guarantee; WETH is 1:1 ETH only by `withdraw`, paid to the account.
- Never reserve, bind, lock or allocate a guessed token ID; never touch 636/640.
- Never count WETH pooled or twice; each right's backing is at its own account.
- Never say "deployed", "funded", "minted" or "locked" until the transaction
  hash and the on-chain reads are recorded.
- Oracle floors 315/22 are inputs and need valuation evidence before use; the
  500 ETH no-TWAP cap only permits them, it is not evidence.
- Status to repeat when asked: **HOLD — four contracts prepared and tested
  (113/113 on `aa9c999`), not deployed; NFTs unminted; no accounts; no WETH;
  two owner decisions open (funding address, per-lock cap).**
