# Getting the value out as ETH in a wallet

Three places hold value in this system, and only one of them is ETH in a contract.
This note says, for each, whether it can reach a wallet, by what call, and what
that call needs.

## 1. An ERC-6551 account's own ETH — the one real route

An ERC-6551 account is a contract, and it already holds ETH **as ETH** — the
standard requires `receive()`. It is not wrapped and needs no unwrapping. To make
it appear in your wallet there is one call, from a valid signer:

```solidity
// as the holder of the bound token, sign a transaction to the account:
IERC6551Executable(account).execute(
    wallet,          // to
    amount,          // value, in wei — ETH, not WETH
    "",              // data, empty for a plain transfer
    0                // operation: 0 = CALL
);
```

- `isValidSigner` is the **holder of the bound token** (the standard's default),
  so the call must come from the wallet that holds the NFT — not from this project.
- Each call bubbles up on failure and bumps `state()`.
- There is no standing allowance and no protocol-side sweep: a marketplace or a
  contract cannot pull ETH out of the account, and a sale does not carry it
  (EIP-6551's own "Fraud Prevention" note: the seller can drain first).
- If the NFT was transferred into its own token-bound account, that is an
  ownership cycle and both the token and the ETH become unreachable — the
  standard's own warning.

So the "best way" is the only way: the holder signs `execute` to their own wallet.

## 2. Vault 2's 630 ETH — a recorded face, not a balance

| Read | Value |
| --- | --- |
| `totalLockedFaceETH()` on the clone `0x7B9f…` | 630e18 — **two** lock records of 630e18, both naming tokens 636 and 640 |
| `lockCount()` on the verified `0x7048…` | **0** — nothing is locked there |
| ETH at `0x7B9f…` | **0** (Blockscout `coin_balance`) |

There is no ETH at the vault to send. The 630 is a number in a lock store on an
unverified clone; a wallet receives ETH from it only after something supplies ETH
to that clone or its account — a transaction, not a read.

## 3. The credit bridge — the only contract that holds ETH

| Read | Value |
| --- | --- |
| `bridgeBalance()` on `0xb414…` | **0** |
| `bridgeBalance()` on the V2 bridge `0x4e66…` | **0.03 ETH** |
| `MAX_DEPLOYMENT_ETH` on both | 6,391 ETH |

Its route to a wallet is the draw: the bridge turns credit into **WETH**
(`testHop6DeliversWethToTheWallet`), not ETH — so the wallet gets WETH, and
turning WETH into ETH is `WETH.withdraw(amount)` from the wallet itself. That
draw needs a delegation and credit, and today the delegatee has 0 collateral and
0 allowance, so it reverts before a signature matters.

## The answer in one line

**The only value that already is ETH is what a token-bound account holds, and the
only call that puts it in a wallet is `execute(wallet, amount, "", 0)` by the
holder of the token.** The protocol's 630 ETH is a recorded face, and its bridge
delivers WETH, not ETH.


## 4. The NFT is not ETH, and the wallet spends it

Read from the verified source of the collection `0x0c06…e3A4`
(`EWB-Lock-Adapter/docs/EWB-NFT-Contract-Source.txt`), a token is an ERC-721 ID
with **no ETH in it and no function that pays ETH to its holder**:

| Function | What it does | What it pays |
| --- | --- | --- |
| `mint(bytes32[],uint256)` | mints at `tokenPrice * _mintAmount` | the contract takes ETH; the minter pays |
| `airdropList` / `airdropUser` | mints to a list or one address, `onlyOwner` | nothing |
| `pushTokenIds(uint16)` | fills `tokenPool` with IDs 1..N, up to `MAX_SUPPLY` 10,000 | nothing |
| `withdraw()` | `onlyShareholder`; splits `whitelistSales` 57% / 40% | to **three shareholders**, not to holders |
| `setPrice(uint256)` | sets `tokenPrice` — the **mint** price, not a redemption price | nothing |

There is **no `burn`, no `redeem` and no per-token ETH payout** in the source. So a
token cannot be "spent for ETH" by any function in this contract: the only value a
token ever had is what a buyer paid for it at mint (**`tokenPrice()` 0.1 ETH** live,
0.3 ether in the source), and that ETH went to the contract and, through
`withdraw()`, to the shareholders.

So the two halves of the sentence are each true and each a limit:

- **the wallet spends them**: the wallet `0xc82A…46cf` holds the tokens and disposes
  of them — locking them is the spend, and that is a state change the wallet signs,
  not a payment the contract makes;
- **the tokens are not ETH**: a token is a right, and the ETH in this system is at
  the mint, at the vault's face record, or the 0.03 ETH in the bridge — never
  inside a token.

One finding in the same source, unrelated to the value: `_random(counter)` derives
a token ID from `block.difficulty` (0 after the Merge), `block.timestamp`, a
counter and `msg.sender` — so a minter can predict, and re-roll by
rearranging `_clientNumber + _iterator`, the ID it will get. It is a
fairness finding in the NFT, not a value one.
