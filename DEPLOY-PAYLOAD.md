# EWB Aave route — prepared deployment package (review only)

2026-12-19. Source commit `72b22fc`, compiler solc 0.8.19 / optimizer 200 /
`evm_version = "cancun"` / `viaIR = false`. Nothing is deployed, signed or
broadcast. `deploy-payload.json` is the machine-readable copy.

## Guardrails

- **Not ready to deploy until the owner gives separate production approval.**
  The contract source and fork tests are complete; deployment, collateral,
  delegation and drawdown approvals remain pending.
- **No deployment or drawdown is authorised by this file.** Transaction
  authorisation remains NOT GRANTED.
- **Owner and recipient confirmed as the same wallet:** both
  `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf`; the deployment wallet is the
  same address. The roles remain distinct in the contract: `owner_` alone
  controls `borrowFor`, `repayFor`, `forwardUSDC`, `setRecipient`,
  `setRepaymentReserve` and `setBorrowCap`; `recipient_` is the only address
  `forwardUSDC` pays. The contract cannot distinguish them by address, so the
  separation is a role constraint, not an address constraint.
- **Forwarding policy is explicit — default reserve 0.** `repaymentReserve`
  defaults to 0, so borrowed principal can be forwarded to the recipient
  (`borrow 5,000 → forward 5,000 → recipient receives 5,000`). Repayment must
  then be funded separately: at repayment, read the actual Aave variable debt
  (principal plus accrued interest), fund the delegatee with that USDC, and call
  `repayFor`. If the owner prefers to keep principal at the delegatee, calling
  `setRepaymentReserve(amount)` keeps that much USDC before forwarding.
- **Interest is an operating cost:** `repayFor` reads the actual variable debt
  at repayment time and caps the repayment at it; a shortfall reverts
  `InsufficientUSDC`, and a partial repayment leaves residual debt and
  outstanding principal.
- **No broadcast is performed from this chat.** The owner signs and sends from
  their own wallet after approval.

## Contracts, in deployment order

| # | Contract | Constructor | Bytecode SHA-256 (of `forge inspect … bytecode` hex) |
| --- | --- | --- | --- |
| 1 | `EWBTokenBoundAccount` (`contracts/EWBTokenBoundAccount.sol`) | `()` — no arguments | `7f45c44db412e50bcfdb129fd72e87e848706d267a687d112bb26b05cb302ac6` |
| 2 | `EWBDrawdownDelegatee` (`contracts/EWBDrawdownDelegatee.sol`) | `(address owner_, address recipient_)` | `f8800e8ed9122efbb3401636c8fda520cb7998b8a6a2f8090541547b84f6bf40` |
| 3 (optional) | `EWBRingFence6551` (`contracts/EWBRingFence6551.sol`) | `(address accountImplementation_, address owner_, bytes32 salt_)` | `dfcf42a6ae454402b6f3c4e57f1d9ba01b09b50db460e6ccadf578f5766f0964` |

Hashes were printed by GitHub Actions job `155922967252` on `72b22fc`; the same
job ran `forge test` at pinned fork block `26666644` with **27 tests passed, 0
failed** (6 account tests, 11 ring-fence tests including both 636/640 accounts,
10 delegatee fork tests including the full borrow → forward → repay cycle).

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

## Confirmed configuration

| Setting | Value |
| --- | --- |
| Network / chain ID | Ethereum Mainnet / 1 |
| Deployment wallet | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| `EWBDrawdownDelegatee` owner_ | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| USDC recipient_ | `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` |
| ERC-6551 salt | zero (`0x00…00`) |
| NFT collection / token IDs | `0x0c06…e3A4` / 636 and 640 |
| Initial draw proposal | 5,000 USDC (pending approval) |
| Borrow cap | 10,000 USDC (`10000000000`) |
| Minimum health factor | 1.5e18 |
| Repayment reserve default | 0 (forward principal; fund repayment separately) |
| ETH ring-fence | optional, not approved |

## Unresolved inputs — required before deployment

1. **Repayment funding source** — principal plus accrued interest must be
   funded into the delegatee separately; confirm the source and process.
2. **Final borrow amount / limits** — proposed 5,000 USDC draw and 10,000 USDC
   cap, pending approval.
3. **Optional ETH ring-fence** — include `EWBRingFence6551` only if that path is
   in scope; choose and record a verified `seizureRecipient` (no Circle address
   assumed).
4. **Independent review and explicit approvals** — deployment, collateral and
   delegation transactions, and the initial drawdown are separate approvals.

## Emergency response (documented; not live-tested beyond the cap test)

- **Stop new borrows:** owner calls `setBorrowCap(1)`; any new borrow then
  exceeds the cap (`totalOutstanding + amount > cap`). Existing debt remains.
- **Change recipient:** owner calls `setRecipient(newRecipient)` (non-zero).
- **Repay:** fund the delegatee with the actual Aave debt including interest and
  call `repayFor`.
- **Revoke delegation:** the token-bound account holder calls
  `execute(USDC_DEBT, 0, approveDelegation(delegatee, 0), 0)`.
- There is no pause function; the stop is the cap plus revocation and repayment.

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
