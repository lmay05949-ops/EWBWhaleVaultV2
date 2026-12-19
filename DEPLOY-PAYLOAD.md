# EWB Aave route — prepared deployment payload (review only)

2026-12-19. Source commit `3f5c244`, compiler solc 0.8.19 / optimizer 200 /
`evm_version = "cancun"` / `viaIR = false`. Nothing is deployed, signed or
broadcast. `deploy-payload.json` is the machine-readable copy.

## Guardrails

- **Not ready to deploy until the inputs below are confirmed by the owner.** The
  prepared payload names placeholders as `null`; no address is guessed.
- **No deployment or drawdown is authorised by this file.** Transaction
  authorisation remains NOT GRANTED.
- **Owner and recipient confirmed as the same wallet:** both
  `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`. The roles remain distinct in
  the contract: `owner_` alone controls `borrowFor`, `repayFor`, `forwardUSDC`,
  `setRecipient` and `setBorrowCap`; `recipient_` is the only address
  `forwardUSDC` pays. The contract cannot distinguish them by address, so the
  separation is a role constraint, not an address constraint.
- **Repayment and forwarding are coupled.** `forwardUSDC` can pay out only USDC
  above `totalOutstanding`, so borrowed principal is reserved for repayment.
  Aave interest accrues separately and is an operating cost: at repayment,
  `repayFor` reads the actual variable debt (`balanceOf(onBehalfOf)`, including
  interest) and caps the repayment at it, so the delegatee must be funded with
  USDC covering the actual debt (principal plus interest) to clear it; a shortfall
  reverts `InsufficientUSDC`, and a partial repayment leaves residual debt and
  residual outstanding principal. Interest is not part of the `totalOutstanding`
  forwarding reserve and must be funded separately.
- **No broadcast is performed from this chat.** The owner signs and sends from
  their own wallet after approval.

## Contracts, in deployment order

| # | Contract | Constructor | Bytecode SHA-256 (of `forge inspect … bytecode` hex) |
| --- | --- | --- | --- |
| 1 | `EWBTokenBoundAccount` (`contracts/EWBTokenBoundAccount.sol`) | `()` — no arguments | `7f45c44db412e50bcfdb129fd72e87e848706d267a687d112bb26b05cb302ac6` |
| 2 | `EWBDrawdownDelegatee` (`contracts/EWBDrawdownDelegatee.sol`) | `(address owner_, address recipient_)` | `7fda9090912862aa32f351fe8f380bea21dfa34e505012fac9dd370456fd1c0c` |
| 3 (optional) | `EWBRingFence6551` (`contracts/EWBRingFence6551.sol`) | `(address accountImplementation_, address owner_, bytes32 salt_)` | `dfcf42a6ae454402b6f3c4e57f1d9ba01b09b50db460e6ccadf578f5766f0964` |

Hashes were printed by GitHub Actions job `155917229449` on `3f5c244`; the same
job ran `forge test` with **22 tests passed, 0 failed** (6 account tests, 10
ring-fence tests, 6 delegatee fork tests).

## Constructor calldata

```sh
# 1. EWBTokenBoundAccount — no constructor arguments
forge create contracts/EWBTokenBoundAccount.sol:EWBTokenBoundAccount \
  --rpc-url "$RPC" --ledger

# 2. EWBDrawdownDelegatee — owner and recipient are two distinct inputs
cast abi-encode "constructor(address,address)" <OWNER> <RECIPIENT>

# 3. EWBRingFence6551 (optional) — implementation from step 1
cast abi-encode "constructor(address,address,bytes32)" <IMPLEMENTATION> <OWNER> <SALT>
```

## Fixed Mainnet identities (chain ID 1)

| Component | Address |
| --- | --- |
| ERC-6551 registry | `0x000000006551c19487814612e58FE06813775758` |
| EWB NFT collection | `0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4` |
| Token IDs | 636 and 640 |
| Aave V3 Pool | `0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2` |
| WETH | `0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2` |
| USDC | `0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48` |
| USDC variable debt token | `0x72E95b8931767C79bA4eE721354d6E99a61D004` |

`EWBDrawdownDelegatee` defaults: `borrowCap = 10,000 USDC` (`10000000000`),
`MIN_HEALTH_FACTOR = 1.5e18`; `forwardUSDC` pays only the configured recipient.

## Unresolved inputs — required before deployment

1. **`EWBDrawdownDelegatee` `owner_`** — **confirmed**:
   `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`.
2. **Recipient** — **confirmed**: `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`
   (same wallet as `owner_`; roles remain distinct).
3. **Deployment wallet** for `EWBTokenBoundAccount` and for `EWBDrawdownDelegatee`.
4. **Account salt** — proposed zero; must be recorded before use.
5. **Repayment funding source** — `forwardUSDC` reserves `totalOutstanding`
   (principal); USDC for repayment must be funded separately and must cover the
   actual Aave debt including accrued interest at repayment time.
6. **Borrow amount / limits** — proposed 5,000 USDC draw and 10,000 USDC cap.
7. **Optional ETH ring-fence** — include `EWBRingFence6551` only if that path is
   in scope; choose and record a verified `seizureRecipient` (no Circle address
   assumed).

## Deployment order after approval

1. Confirm source commit, bytecode hashes and compiler settings.
2. Deploy `EWBTokenBoundAccount`; record address, tx hash, bytecode hash and
   verified source.
3. Derive and create accounts 636 and 640 with the registry; record both addresses
   and verify `token()` and current `ownerOf`.
4. Deploy `EWBDrawdownDelegatee(owner_, recipient_)`; record address, tx hash and
   verified source.
5. Holder authorises the account's WETH supply and
   `approveDelegation(delegatee, amount)` on the USDC variable debt token.
6. Run a small controlled borrow/forward/repay cycle only after separate
   authorisation; record every transaction; at repayment read the actual Aave
   debt including accrued interest and fund that amount.
7. Optionally deploy `EWBRingFence6551` and set a verified seizure recipient.

Steps 2–7 have not been run. No wallet, signature, approval, borrow or transfer
has occurred; no funds moved.
