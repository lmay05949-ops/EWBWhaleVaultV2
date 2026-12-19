# EWB Whale Vault V2 — deployment preparation status (unsigned)

2026-12-19. Read-only preparation for the Mainnet deployment instruction. No
transaction has been signed, sent or confirmed; the deployment wallet has not
been connected and no deployment address or transaction hash exists yet. This
file records what the developer prepared and what still needs the owner's wallet
signature.

## Source and build confirmed

- Source commit `72b22fc`; documentation commit `ca33bb9`; working tree clean.
- Compiler solc 0.8.19, optimizer 200, `evm_version = "cancun"`, `viaIR = false`.
- CI at `ca33bb9` (job `155923796893`): `forge build` passed; `forge test`
  **27/27 passed** at pinned fork block `26666658`; bytecode hashes unchanged
  from `72b22fc`.
- Bytecode SHA-256 (of `forge inspect … bytecode` hex):
  - `EWBTokenBoundAccount`: `7f45c44db412e50bcfdb129fd72e87e848706d267a687d112bb26b05cb302ac6`
  - `EWBDrawdownDelegatee`: `f8800e8ed9122efbb3401636c8fda520cb7998b8a6a2f8090541547b84f6bf40`
  - `EWBRingFence6551` (optional): `dfcf42a6ae454402b6f3c4e57f1d9ba01b09b50db460e6ccadf578f5766f0964`

## Live read-only check of the deployment wallet (block 26666685)

RPC: `https://ethereum-rpc.publicnode.com`. No wallet connection, no signature.

| Read | Value |
| --- | --- |
| Deployment wallet | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| `eth_getTransactionCount(latest)` | **685** |
| ETH balance | **0.000193226908279146 ETH** |
| `eth_gasPrice` / base fee | 0.052144 gwei / 0.052142 gwei |
| Implementation address already has code? | **No** (`0xCe3f…` has no code yet) |
| `ownerOf(636)` | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| `ownerOf(640)` | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |

Gas note: at the observed 0.052 gwei gas price, the 0.000193 ETH balance
covers roughly 3.7M gas. The two deployments plus account-creation transactions
must fit inside that; the owner must confirm the balance is sufficient or top it
up before signing (deployment gas has not been estimated in this chat).

## Predicted addresses — not yet deployed

Predicted from the current deployment-wallet nonce, assuming no other
transaction leaves that wallet first. The implementation prediction is at nonce
685; the two account addresses are derived by the canonical registry from that
implementation, salt zero, chain 1 and the EWB NFT. **They are predictions for
review, not confirmed addresses.**

| Item | Predicted address |
| --- | --- |
| `EWBTokenBoundAccount` implementation (nonce 685) | `0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC` |
| ERC-6551 account for token 636 | `0x58Ab7d66c4d560570EB03C7eC252192CD91bEbeF` |
| ERC-6551 account for token 640 | `0xcd4f5D9879Cbc9ad4F7350Cc81BFE42b6033DC0A` |
| `EWBDrawdownDelegatee` | depends on the sender/nonce used for account creation; not fixed until those transactions exist |

Account derivation was read from the registry's `account(implementation, salt,
chainId, tokenContract, tokenId)` at block `26666685` with
implementation `0xCe3f…f0FC`, salt zero, chain 1, NFT `0x0c06…e3A4`.

## Deployment order still requiring the owner's signature

1. **Deploy `EWBTokenBoundAccount()`** — no constructor arguments; record tx
   hash, address, receipt and bytecode hash; verify source; confirm the predicted
   implementation address matches.
2. **Create accounts 636 and 640** through the registry at
   `0x000000006551c19487814612e58FE06813775758` using the deployed
   implementation, salt zero, chain 1 and the EWB NFT; verify returned addresses
   and `token()` bindings.
3. **Deploy `EWBDrawdownDelegatee(owner_, recipient_)`** with both
   `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`; verify owner, recipient,
   `borrowCap` (10,000 USDC), `repaymentReserve` (0), Pool and USDC constants,
   and source.
4. Record all addresses, transaction hashes, receipts, verification links and
   constructor arguments.

Unsigned transaction review is needed before each signature: exact calldata,
gas limit, max fee, chain ID 1, nonce, and the predicted/confirmed address.
No collateral transfer, token approval, Aave delegation, borrow, forward,
repayment or ETH ring-fence deployment is authorised by this phase.
