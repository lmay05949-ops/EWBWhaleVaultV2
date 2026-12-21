# Atomic ERC-6551 token — Ballet Coins list

Read-only record, 2026-12-20. Nothing here is signed, deployed or moved. A value not read is `Unavailable`, never invented.

## 1. The Ballet wallet in the screenshot — the reads match `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`

Read at block **26677719** (`balanceOf(0xc82A…46cf)` on each token, `decimals()` on each):

| Screenshot row | Screenshot | Live read | Units |
| --- | --- | --- | --- |
| USDC | £1 | **1,324,975** (6 decimals = 1.324975 USDC) | 2,186 bytes of code |
| Aave | 0.02258 | **0.02258 AAVE** | 18 decimals |
| Cronos | 29.29309625 | **29.29309625 CRO** | 8 decimals |
| Perpetual Protocol | 4.7756942 | **not re-read** (address mistyped in the read; `Unavailable` here) | — |
| EWB Layer 1 NFT Liquidation Layer / L1T (`0x5871…732C`) | 10,000 | **10,000 L1T** | 18 decimals |
| EWB Layer 1 (`0xbe56…7e38`) | (one L1T row shows 10,000) | **10,000 L1T on this second L1T contract too** | 18 decimals |
| EWB Layer 2 Utility Liquidation Layer / L2T | 10,000 | **10,000 L2T** | 18 decimals |
| EWB Layer 3 Credit Extraction Layer / L3T | 9,999.95 | **9,999.95 L3T** | 18 decimals |

Two points to keep straight: the screenshot's single L1T row reads 10,000, but **two** L1T contracts (0x5871… and 0xbe56…) each read 10,000 for this wallet — 20,000 across the two, so the screenshot is showing one of them; and L3T reads **9,999.95**, not 10,000. The shown "REAL Bitcoin" address AA098281 is the Bitcoin wallet; these are ERC-20 rows of the EVM wallet `0xc82A…46cf`.

## 2. Why the ERC-6551 account is not in that list yet, and what puts it there

Ballet's **Coins** tab lists ERC-20 tokens. The ERC-6551 account is not an ERC-20: it is a token-bound smart account (one per minting right, bound to the collection `0x0c06…e3A4`). Two routes to "sitting like this" in the tokens section:

- **An atomic ERC-20 for the ERC-6551 route** — `contracts/AtomicErc6551Token.sol` (this commit): name and symbol are owner-supplied constructor arguments (not invented), `decimals()` 18 (as the layer tokens read), the whole supply is minted once in the constructor to `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`, no owner/mint/burn afterwards, no proxy/delegatecall/selfdestruct.
  - **1:1 backed by USDC, read not assumed:** supply = `USDC.balanceOf(backingAddress)` × 1e12 (USDC is 6 decimals; one whole token is 1 USDC). The constructor requires a non-zero backing read (`BackingShort`); `backingUsdc()` and `fullyBacked()` are live reads; `transfer`/`transferFrom` revert `UnderBacked` while the backing read does not cover the whole supply; a failed USDC read reverts `BackingUnavailable`, never zero. No redemption: nothing is sent or burned for USDC by this contract; redeeming is the holder's own call.
  - Add it in Ballet's Coins tab by its deployed contract address once deployed. Until then its address is `Unavailable`.
- **The ERC-6551 account itself** sits in Ballet's **NFTs** tab (the token-bound account), once the fresh token exists and its account is created. The fresh token IDs are not known yet (`totalSupply()` 681, owner holds 18 at block 26677348), and the recorded implementation `0xCe3f…f0FC` has no code.

## 3. Lock first, then the token

The order the owner confirmed:

1. **Lock first:** the per-right lock (`reserveRight(tier, purpose, expiresAt)` on `EWBWhaleVaultFresh`, 22 / 315 / 315 ETH faces, no token ID) — or, on the deployed verified vault, `setTokenTiers`/`lockMintingRights` (blocked: `tiersLocked()` true, 0 locks; oracle floor 4.29 ETH out of band).
2. **Mint:** the collection `mint(merkleProof, 1, clientNumber)` with `msg.value == tokenPrice()` — live read `0.1 ETH` (`100000000000000000` wei at block 26677711; the source default is 0.3 ETH). The actual token ID is captured from the collection's `_safeMint` callback (`onERC721Received`), never guessed; 636 and 640 are the old pair.
3. **The ERC-6551 implementation and its accounts:** deploy `EWBTokenBoundAccount` (no constructor args), record its runtime `keccak256(code)`, then `createAccount(implementation, salt 0, 1, 0x0c06…e3A4, tokenId)` through the canonical registry `0x000000006551C19487814612E58FE06813775758`; read `token()`, `owner()`, code and balances.
4. **Bind and finance:** `bindRight(lockId, tokenId)` is `onlyOwner` (`0xc82A…46cf`), with the account holding its own WETH for the face; the USDC credit bridge finances only an active lock, from its funding address.

**Wallet read before any signing:** `0xc82A…46cf` held **0.038080306908279146 ETH**, nonce **685**, at block 26677711 — 0.062 ETH short of the 0.1 ETH live mint price before gas. Re-read the balance and nonce before signing. Nothing is signed, broadcast or deployed by this package.
