# Safe Etherscan review and signing procedure — three fresh rights

Read-only preparation, 2026-12-19. Nothing below authorises a transaction.
Owner signs each transaction from `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`
in their own wallet; no private key or seed phrase is requested, stored or sent.
All reads were at block `26672361`; every transaction must be reviewed against
its exact function, arguments, value, target and chain ID 1 before signing.

## 1. Read-only checks before any wallet is connected

Use Etherscan **Read Contract** (or the read-only pages) and record the block for
each result:

1. Collection `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4`:
   `paused()` = false, `isPoolSet()` = true, `tokenPoolCount()` = 9,319,
   `totalSupply()` = 681, `tokenPrice()` = 0.1 ETH, `owner()` =
   `0xCbe253E5363C13bff96974BDA6fA0cc25D949696`, `whitelistTokensCount()` = 72,
   `whitelistSales()` = 0, `defaultSales()` = 0; `ownerOf(636)` and
   `ownerOf(640)` = `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`.
2. Vault `0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529`: `owner()` = `0xc82a…`,
   `oracle()` = `0x5a82a37899219f58cBd21D7F1873554eb5A21bEe`,
   `lockCount()` = 0, `tiersLocked()` = true, `totalLockedFaceETH()` = 0,
   `creditBridge()` and `deltaVault()` = `0x6EF4276FC86d0Bf3DCC0321eeA18fbe6400e9D41`.
3. ERC-6551 registry `0x000000006551c19487814612e758FE06813775758`:
   `eth_getCode` = 571 bytes (present).
   Recorded implementation `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC`:
   `eth_getCode` = **0 bytes — Not deployed**. No fresh ERC-6551 account can be
   read or funded yet, and no WETH balance can count as backing.
4. WETH `0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2`: confirm code; read
   `WETH.balanceOf(account)` for each future account. `1 WETH = 1 ETH` by
   `WETH.withdraw`; WETH is neither USDC nor automatically withdrawable ETH.
5. Confirm the collection owner `0xCbe253E5363C13bff96974BDA6fA0cc25D949696` and
   the vault owner `0xc82A…46cf` are different addresses. `setPaused(bool)` and
   `setPrice(uint256)` on the collection are collection-owner-only;
   `lockMintingRights` on the vault is vault-owner-only.

## 2. The two structural constraints to resolve before signing

### A. The verified V1 vault cannot accept new tiers

`0x7048…` has `tiersLocked() == true` and `lockCount() == 0`, so
`setTokenTiers([r1,r2,r3], [1,0,0])` will revert `TiersAlreadyLocked`.
Do not send it to `0x7048…`. Choose one route first:

- **Fresh verified vault deployment**: deploy a new `EWBWhaleVault` with
  constructor `_oracle = 0x5a82a37899219f58cBd21D7F1873554eb5A21bEe`; its owner
  is hardcoded to `BALLET_WALLET` `0xc82A…`. Verify the new source and address;
  then use the calls in §3. This is a new deployment and needs separate approval.
- **Clone `0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08`**: `tiersLocked()` is
  false, `lockCount()` is 2 (636 and 640), and its source is unverified. Etherscan
  may not present a verified Write Contract ABI unless the ABI/source is supplied;
  label it unverified and do not reuse its two old locks as the fresh rights.

### B. The collection does not enforce the vault lock

None of `mint`, `airdropList` or `airdropUser` reads the vault, a lock ID or
`isMintingRightLocked`. `mint(bytes32[],uint256,uint256)` is public payable;
with `paused() == false`, `isPoolSet() == true`, `tokenPrice()` 0.1 ETH and 9,319
tokens remaining, any address can mint random token IDs to itself. There is no
function to choose a specific token ID; `_random` uses `block.difficulty` (0 after
the Merge), `block.timestamp`, a counter and `msg.sender`, and `_mint` takes a
random index from the private `tokenPool`.

Consequences:

- **Lock-before-mint cannot be guaranteed by the collection** unless the
  collection owner pauses it (`setPaused(true)`, collection-owner-only) and the
  owner mints themselves, or a new/wrapped minter is deployed and authorised.
- If you mint with the public `mint` first, you cannot know the three token IDs
  in advance; read them from the `Mint` logs afterwards and then set their tiers
  and lock them. Do not preset tiers or locks for IDs you guessed.
- The collection owner is not `0xc82A…`, so `airdropList`/`airdropUser` and
  `setPaused` need the collection owner's signature or cooperation; they cannot be
  sent from the 0xc82A vault-admin wallet alone.

## 3. Etherscan Write Contract sequence after approval

Etherscan Write Contract requires the contract's verified source/ABI. Connect only
the owner wallet on chain 1 (`Ethereum Mainnet`). Before each signing prompt check
the target address, function name, argument values, ETH value and network.

### Step 1 — Deploy the vault if the fresh-vault route is approved

Deploy `EWBWhaleVault(_oracle = 0x5a82a37899219f58cBd21D7F1873554eb5A21bEe)`
from the owner wallet; record the new address, tx hash, block, receipt and verified
source. Confirm `owner()` is `0xc82A…`, `oracle()` is `0x5a82…`, `tiersLocked()`
is false and `lockCount()` is 0. Do not proceed on the old verified `0x7048…`.

### Step 2 — Obtain the three fresh token IDs

- Decide who pauses/mints: if lock-before-mint is required, the collection owner
  `0xCbe253E5363C13bff96974BDA6fA0cc25D949696` must pause the collection and
  the minter must be agreed. If the public `mint` is used, mint first and read the
  actual IDs.
- On Etherscan Write Contract for the collection, `mint` has parameters
  `_merkleProof` (`bytes32[]`; `[]` if not claiming a whitelist allocation),
  `_mintAmount` (`uint256`; `3`), `_clientNumber` (`uint256`; owner-chosen
  integer) and payable value `0.3 ETH` at the current 0.1 ETH price. This is a
  public transaction signed by `0xc82A…`; confirm `paused` is false and the
  price is still 0.1 ETH before signing.
- After the transaction, read its `Mint` logs and `ownerOf(id)` for each minted
  ID; confirm each is `0xc82A…` and none is 636 or 640. Record the three actual
  token IDs as `r1`, `r2`, `r3`. Airdrop functions are collection-owner-only and
  also choose random IDs; do not assume they can be sent by `0xc82A…`.

### Step 3 — Deploy the ERC-6551 implementation and create three accounts

Only after a separately approved implementation deployment:

1. Deploy `EWBTokenBoundAccount` (no constructor arguments) from the owner wallet;
   record its address, tx hash, block, receipt, bytecode hash and verified source.
   The earlier predicted address `0xCe3f…f0FC` is valid only if no other
   transaction from that wallet precedes this deployment.
2. On the canonical registry `0x000000006551c19487814612e58FE06813775758`, use
   Write Contract `createAccount(address implementation, bytes32 salt, uint256
   chainId, address tokenContract, uint256 tokenId)`:
   - `implementation` = the deployed implementation address;
   - `salt` = `0x0000000000000000000000000000000000000000000000000000000000000000`;
   - `chainId` = `1`;
   - `tokenContract` = `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4`;
   - `tokenId` = `r1`, then `r2`, then `r3` (three transactions).
   Read the predicted account before creating each; record each returned account,
   tx hash, block, code and `token()` binding. An empty code result prints
   `Not deployed`; never count it as a zero balance.

### Step 4 — Verify and fund the separate WETH backing

For each right, before it is counted as backed:

1. Read `WETH.balanceOf(account)` = `0` and `eth_getCode(account)` = empty first;
   record `Not deployed`/not yet funded, not `0` backing.
2. Fund right 1 with **22 WETH**, right 2 with **315 WETH**, right 3 with
   **315 WETH** — each in its own account, from the owner wallet via WETH
   `transfer(address to, uint256 amount)` (value 0; exact amounts; never pooled).
3. Read `WETH.balanceOf(account)` for each and confirm 22 / 315 / 315 and that
   `eth_getCode` is non-empty; record block, timestamp and addresses. No USDC or
   ETH is claimed from this balance; WETH is redeemed only through `WETH.withdraw`.

### Step 5 — Set tiers and lock the actual three IDs on the fresh vault

On the fresh verified vault (not the old verified `0x7048…`), from the owner
wallet `0xc82A…`:

1. Read `tiersLocked()` = false and `lockCount()` = 0.
2. `setTokenTiers(uint256[] tokenIds, uint8[] tiers)` with
   `tokenIds = [r1, r2, r3]` and `tiers = [1, 0, 0]`:
   tier 1 = SUPER_RARE (22 ETH) for r1; tier 0 = EPIC (315 ETH) for r2 and r3.
   Value 0; owner-only. Read `tokenTiers(r1/r2/r3)` back: tier and `assigned = true`.
3. `lockTiers()` (owner-only, value 0) only after step 2 is verified; read
   `tiersLocked()` = true. This is irreversible.
4. Recommended: one `lockMintingRights(uint256[] tokenIds, string purpose,
   uint256 expiresAt)` per right, with `[r1]`, `[r2]`, `[r3]` in separate calls,
   a recorded purpose and a future expiry (or 0 where no expiry is intended).
   The source creates one lock per call; the three calls give three independent
   lock IDs and faces. Value 0; owner-only. Record each returned lock ID.
   If the owner chooses one combined call with `[r1,r2,r3]`, record that it makes
   one lock for all three instead.
5. Read `getLock(lockId)` for each: token ID, face `22 ETH` / `315 ETH` /
   `315 ETH`, active and expiry; `totalLockedFaceETH()` should be **652 ETH**;
   `isMintingRightLocked(r1/r2/r3)` = true; `tokenIdToLockId` matches; and
   `ownerOf` for 636/640 is unchanged and excluded.

### Step 6 — Record post-signing evidence

Record for every transaction: target, selector/function, exact arguments, value,
chain ID 1, nonce, tx hash, block, receipt status, gas used, and Etherscan link.
Do not call anything signed or sent until the owner has reviewed and signed it from
their own wallet; no private key or seed phrase is supplied.

## 4. Pre-signing stop conditions

Stop and do not sign if any of these differs from the reviewed values:

- chain ID not 1; wallet not `0xc82A…` where the vault owner is required;
- collection `paused()` true (public mint would revert), `isPoolSet()` false,
  price not 0.1 ETH, or collection owner other than recorded;
- vault `tiersLocked()` already true for the fresh-tier call; tier values not
  `[1,0,0]`; r1/r2/r3 include 636 or 640; any fresh ID not owned by `0xc82A…`;
- oracle floor not within ±5% of the batch average face (`SNAPSHOT_MAX_DEV_BPS`
  500), the batch average is used rather than each token's floor, or a floor above
  50 ETH is proposed while `ewbPool()` is zero (`MAX_MANUAL_FLOOR_NO_TWAP`);
  current `manualFloorETH()` is 4.29 ETH; see `DEEP-AUDIT-THREE-RIGHTS.md`; no duplicate
  token ID in one lock call (the deployed `lockMintingRights` does not reject `[x,x]`);
- implementation or account code empty when it is being used as backing or funding
  a WETH amount; any WETH balance below 22 / 315 / 315 or pooled between rights;
- any `mint` amount/value/ID/function or target address that was not in the
  reviewed transaction.

No transaction has been sent by this procedure; nothing is authorised by it.
