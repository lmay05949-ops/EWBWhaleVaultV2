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
