# EWB deed credit wrapper — source, bytecode and verification package

Public mirror of branch `feat/deed-credit-handshake` in `EWB-Lock-Adapter`
(commit `3958c66`), so the files can be read without signing in to GitHub.
Nothing is deployed, signed or broadcast. Financial HOLD.

- `contracts/EWBDeedCreditHandshake.sol` — wrapper: Ballet is the Aave debt
  account and delegator; binds the deed and Whale V1 lock over rights 761 and
  871, checks the exact tranche delegation, borrows USDC variable (mode 2) on
  behalf of Ballet and forwards the USDC to Ballet in the same transaction.
  500,000 USDC non-revolving facility cap; first draw 10,000 USDC.
- `contracts/EWBTwoRightDeedBinding.sol` — interfaces imported by the wrapper
  and the companion deed-binding module.
- `verification/` — ABI, creation bytecode, runtime bytecode template,
  selectors, Etherscan Standard-Json input and the artifact manifest with the
  constructor arguments and their ABI encoding.
- `docs/EWB-Etherscan-Deploy-And-Verify.md` — deployment data, compiler
  settings (0.8.19, paris, optimizer 200, viaIR) and the Etherscan Verify &
  Publish steps.
- `docs/EWB-Deed-Credit-Handshake.md` — route, terms, history and current
  chain state.

Source of record (private repository): `lmay05949-ops/EWB-Lock-Adapter`,
branch `feat/deed-credit-handshake`.

Process (do not skip): `docs/EWB-RouteOne-Loop-Checklist.md` — the full Route One
drawdown loop with every step, the fixed addresses, the 20 WETH over-collateral
choice and the facts that must never be forgotten. Start there each time.
