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
a successful deployment dry run. **None of the four is deployed, no reservation
or binding exists, no ERC-6551 account exists, no WETH is funded.** The three
selected tokens (4283, 5919, 6037) are already minted and held by the
administrator wallet, so no mint is needed. Predicted by the dry run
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

## Agreed allocation (owner-confirmed)

| Token | Tier | Face | Its own WETH | Role |
| --- | --- | ---: | ---: | --- |
| 4283 | 1 SUPER_RARE | 22 ETH | 22 WETH | right 1 |
| 5919 | 0 EPIC | 315 ETH | 315 WETH | right 2 |
| 6037 | 0 EPIC | 315 ETH | 315 WETH | right 3 |
| 6234 | — | — | — | spare, unused |
| **Total** | | **652 ETH** | **652 WETH** | three rights, separately held |

These tokens are already minted and owned by the administrator wallet, so
**no mint step happens**. The **reserve-first route below is the controlling
procedure** for this allocation. Do not use the direct `lockMintingRights` route
for these tokens and do not relabel any other ID as theirs.

## Controlling procedure — reserve first, then bind (existing tokens)

A guessed token ID is never reserved, bound, locked, allocated or funded.
`reserveRight` creates an active, face-valued right record **with no token ID
and no account**; it is not yet a token-level lock (`isMintingRightLocked`
stays false until binding, and the bridge refuses to finance an unbound
reservation because its `tokenIds` list is empty). In this exact order:

0. **Deploy and verify the fresh contracts** (`script/DeployFresh.s.sol`; wait
   for receipts, then read deployed bytecode, `owner`, `oracle`,
   `tiersLocked == false`, `creditBridge` and the bridge's `whaleVault()`).
   Predicted addresses in this file are predictions, not deployment evidence.
   Keep `lockTiers()` uncalled until step 4 has been checked.
1. **Re-read ownership**: `ownerOf(4283)`, `ownerOf(5919)`, `ownerOf(6037)` on
   `0x0c06…e3A4` must each equal `0xc82A…46cf`. Block 26673284 is recorded
   evidence, not a current guarantee. Do not transfer these tokens after
   locking.
2. **Reserve the three rights first** (owner-only, no token ID):
   - `reserveRight(1, purpose, futureExpiry)` → 22 ETH (for 4283);
   - `reserveRight(0, purpose, futureExpiry)` → 315 ETH (for 5919);
   - `reserveRight(0, purpose, futureExpiry)` → 315 ETH (for 6037).
   Record the three reservation IDs; total reserved face 652 ETH.
3. **Open and fund each account** for the actual token IDs 4283, 5919, 6037:
   `createAccount(implementation, 0x0, 1, 0x0c06…e3A4, tokenId)` through the
   canonical registry; `account.code.length > 0`; `token()` returns
   `(1, 0x0c06…e3A4, tokenId)`; then `WETH.balanceOf(account)` must be ≥ that
   right's face (22 / 315 / 315). Never choose an account address by hand;
   never pool WETH; never count another account's balance.
4. **Assign the tiers**: `setTokenTiers([4283, 5919, 6037], [1, 0, 0])`. The
   source comment on `setTokenTiers` says assignment is before any lock; the
   implementation permits it after a reservation, and it is still before
   binding, so call it here and check the three assignments before step 5. Do
   not call `lockTiers()` before the assignment has been checked.
5. **Bind each reservation** (one call per reservation and its token):
   `bindRight(reservation_4283, 4283)`, `bindRight(reservation_5919, 5919)`,
   `bindRight(reservation_6037, 6037)`. The vault refuses `TierMismatch` /
   `TokenNotOwnedByVaultOwner` / `AccountNotDeployed` / `AccountNotBound` /
   `BackingShort` if anything is off.
6. **Verify** per right: the `RightBound` and `MintingRightsLocked` events,
   three distinct lock IDs, the three token IDs (4283, 5919, 6037), three
   distinct account addresses, three separate WETH balances (22 / 315 / 315),
   total face 652 ETH, and `isMintingRightLocked` true for each of the three.
   6234 stays spare.

If fresh tokens are ever chosen instead of these existing ones, the same
procedure applies with the actual IDs read from `Mint` events (never guessed);
that variant needs the mint step, this allocation does not.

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

## Owner decisions (do not invent answers)

1. **Per-lock cap** (`setMaxPerLockUsdc`): **APPROVED BY THE OWNER — 200,000
   USDC per lock** (`200000000000` at 6 decimals). The deploy script has no
   default and still requires `EWB_MAX_PER_LOCK_USDC`; supply `200000000000`.
   **LTV is 81% (8100 bps, owner-set)** — the script sets it explicitly and
   overrides the constructor's 3000 default; term 365 days; max deviation
   500 bps (5%); all checked by the preflight against the approved
   expectations. At the approved cap the cap binds for a 315 ETH right
   (200,000 USDC, against ~394,352 USDC by LTV at the last block's price
   1545.57 ETH/USD), while for the 22 ETH right the LTV binds first
   (~27,542 USDC). Note the 81% LTV leaves a ~19% price buffer before
   liquidation. The admin wallet is also short ~0.000394 ETH for the four
   creations (script dry run: 0.001631215293401597 ETH including
   configuration).
2. **Funding address** (`setFundingAddress`): **the lender is not the
   borrower.** The borrower is the administrator wallet `0xc82A…46cf` (the one
   who wants the loan and receives the USDC); the funding address is the
   separate USDC liquidity provider and must be a **different, named address**
   — do not set `fundingAddress` to `0xc82A…46cf` and do not read the
   borrower's 1.324975 USDC as loan liquidity. **Can be configured after
   deployment**, before any `finance` call; financing is not needed to reserve
   or bind rights. Not named yet; it needs USDC and an `approve` to the bridge
   sent from that address (`finance` pulls from it with `transferFrom`).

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
  500 ETH no-TWAP cap only permits them, it is not evidence. The deploy script
  sets those floors automatically; review the evidence before deployment.
- The collection does not enforce the vault lock (it does not read the vault on
  transfer): keep 4283, 5919 and 6037 in the administrator wallet after they
  are bound. A reservation does not reserve a collection token either.
- The 113/113 test result is recorded on the source baseline `aa9c999`; later
  commits only change docs and scripts. No independent security audit is part
  of the record.
- Status to repeat when asked: **HOLD — four contracts prepared and tested
  (113/113 on `aa9c999`), not deployed; existing tokens 4283 / 5919 / 6037
  held by the administrator wallet (6234 spare), reserve-first route; no
  reserveRight, tier, account, WETH or bind call made yet; owner must approve
  the per-lock cap before deployment; funding address can follow before
  financing.**
