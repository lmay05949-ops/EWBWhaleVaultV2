# EWB Whale Vault V2 — developer go-live report (review only)

2026-12-19. Source `72b22fc` on `EWBWhaleVaultV2` `main`; compiler solc 0.8.19,
optimizer 200, `evm_version = "cancun"`, `viaIR = false`. Nothing is deployed,
signed, approved, borrowed or broadcast. This is the package for review; it does
not authorise production actions.

## 0. Current deployment status (unsigned)

See `DEPLOYMENT-STATUS.md`: source and tests are confirmed, the deployment
wallet was read at block `26666685` (nonce 685, 0.000193226908279146 ETH), and
predicted addresses are recorded for review only. No transaction has been
signed or sent; implementation, accounts and delegatee addresses are not yet
deployed. Deployment awaits the owner's wallet signatures.

## 1. Build and bytecode

| Contract | Constructor | Bytecode SHA-256 (of `forge inspect … bytecode` hex) |
| --- | --- | --- |
| `EWBTokenBoundAccount` | `()` | `7f45c44db412e50bcfdb129fd72e87e848706d267a687d112bb26b05cb302ac6` |
| `EWBDrawdownDelegatee` | `(address owner_, address recipient_)` | `f8800e8ed9122efbb3401636c8fda520cb7998b8a6a2f8090541547b84f6bf40` |
| `EWBRingFence6551` (optional) | `(address accountImplementation_, address owner_, bytes32 salt_)` | `dfcf42a6ae454402b6f3c4e57f1d9ba01b09b50db460e6ccadf578f5766f0964` |

Bytecode hashes are unchanged from `3f5c244` for `EWBTokenBoundAccount` and
`EWBRingFence6551`; `EWBDrawdownDelegatee` changed because the forwarding
policy and reserve setter were added, so the old hash `7fda…d1c0c` no longer
applies.

## 2. Tests

GitHub Actions job `155922967252` on `72b22fc`: `forge build` passed,
`forge test` ran **27 tests, 27 passed, 0 failed, 0 skipped** at pinned Mainnet
fork block `26666644` (`FORK_BLOCK_NUMBER` resolved as latest − 10).

| Test | Result |
| --- | --- |
| Account ownership / `token()` footer | PASS (`testTokenReadsFooter`) |
| NFT transfer ends old signer/holder authority | PASS (`testSignerInvalidAfterTransfer`, `testSignatureValidForSignerAndInvalidAfterTransfer`) |
| `setSigner` holder-only | PASS (`testOnlyHolderCanSetSigner`) |
| Execute only for valid signer / state bump | PASS (`testExecuteValidForSignerAndBumpsState`) |
| Account 636 and 640 binding and derived-address match | PASS (`testForkBothAccountsBind636And640`) |
| Fork withdrawal to the ERC-6551 account | PASS (`testForkWithdrawReachesERC6551Account`) |
| Full 5,000 USDC borrow → forward → recipient → repayment (separate funding) | PASS (`testForkDelegateeBorrowAndRepay`, `testForkDelegateeFullBorrowForwardRepayCycle`) |
| Principal reserve option blocks forwarding until funded | PASS (`testForkDelegateeReserveHoldsPrincipal`) |
| Partial repayment and residual accounting | PASS (`testForkDelegateePartialRepaymentIsAccounted`) |
| Delegation allowance consumed; zero allowance rejected | PASS (`testForkDelegateeBorrowRevertsWithoutAllowance`) |
| No-collateral rejection | PASS (`testForkDelegateeBorrowRevertsWithoutCollateral`) |
| Health-factor < 1.5 rejection | PASS (`testForkDelegateeBorrowRevertsBelowHealthFloor`) |
| Borrow cap rejection | PASS (`testForkDelegateeBorrowRevertsAboveCap`) |
| Only owner can borrow/repay/forward/set recipient/set cap | PASS (`testForkDelegateeOnlyOwner`) |
| Emergency cap stops new borrows | PASS (`testForkDelegateeEmergencyCapStopsNewBorrows`) |
| Forced ETH, seizure, release, holder storage | PASS (`EWB6551Test` 11/11) |

Not demonstrated: a live Aave interest accrual across blocks (fork tests run in
one block; `repayFor` reads and caps at the actual debt), a live emergency
exercise on Mainnet, and an independent security review.

## 3. Repayment / forwarding policy

- `repaymentReserve` defaults to **0**, so the borrowed USDC can be forwarded to
  the recipient. The complete cycle is tested: borrow 5,000 → forward 5,000 to
  recipient → recipient/delegatee has 0 → `repayFor` reverts `InsufficientUSDC` →
  fund 5,000 USDC into delegatee → `repayFor` reduces the account's actual Aave
  debt. Interest is a separate operating cost; read the actual debt
  (`usdcDebt.balanceOf(account)`) and fund it at repayment.
- If the owner prefers to retain principal at the delegatee,
  `setRepaymentReserve(amount)` reserves that much USDC; forwarding above it
  then needs separate funding.
- Partial repayment and shortfall revert are tested.

## 4. Pending owner approvals (not assumed)

| Approval | Status |
| --- | --- |
| Deployment wallet (`0xc82A…46cf`) | Confirmed in the handover |
| Delegatee owner (`0xc82A…46cf`) | Confirmed |
| USDC recipient (`0xc82A…46cf`) | Confirmed |
| Zero salt | Confirmed |
| Repayment funding source | Pending |
| Final borrow amount / limits (5,000 draw / 10,000 cap) | Pending |
| Optional ETH ring-fence and seizure recipient | Pending |
| Independent review | Pending |
| Deployment approval | Pending |
| Collateral and delegation transactions | Pending |
| Initial drawdown | Pending |

## 5. Unsigned transaction plan

Owner signs individually from `0xc82A…46cf` on chain 1, after approval; no
private key or seed phrase is shared with the developer.

1. Deploy `EWBTokenBoundAccount` with no constructor arguments; record tx hash
   and deployed address; verify source.
2. Derive and create accounts 636 and 640 with the canonical registry,
   implementation from step 1, salt zero, chain 1, NFT `0x0c06…e3A4`; record
   both addresses, verify `token()` and `ownerOf`.
3. Deploy `EWBDrawdownDelegatee(0xc82A…46cf, 0xc82A…46cf)`; verify owner and
   recipient on-chain and source.
4. Holder signs account `execute` calls for WETH wrap, Pool approval, WETH
   supply and `approveDelegation(delegatee, amount)` on the USDC variable debt
   token.
5. Run a small controlled borrow/forward/repay cycle only after separate
   authorisation; record every tx hash and balance.
6. Deploy `EWBRingFence6551` only if the ETH route is approved; set a verified
   `seizureRecipient` separately.

Gas estimates, transaction calldata and signed transaction review are to be
produced by the owner's wallet before signing. No transaction has been sent.

## 6. Proposed 48 ETH lock — not on chain (read-only)

`48-ETH-LOCK-ASSESSMENT.md` records the read-only verification of the proposed
48 ETH lock, and is not counted as Aave collateral until the supply is verified.
The owner's plan is now two separate locks of 22 ETH each (44 ETH total), one
against token 636 and one against token 640: `44-ETH-TWO-LOCK-PLAN.md` holds the
prepared calldata, the terms and the reads that block both at block 26666904
(`TierNotAssigned` on the verified vault, `TokenIdAlreadyLocked` on the clone,
and `"MEV: price deviation >5%"` from the oracle on a tiered token).
At block `26666736` the ERC-6551 implementation and both predicted accounts
(`0x58Ab…EbeF`, `0xcd4f…DC0A`) have no code and 0 ETH; the owner wallet holds
0.000193 ETH and every EWB contract 0 ETH except V2's credit bridge at 0.03 ETH.
Actual Aave collateral, borrowing capacity and health factor read 0, 0 and ∞.
If 48 ETH were wrapped and supplied at the block 26666744 reads (WETH
$1,541.68647856, LTV 8100 bps, threshold 8400 bps) the projection is $74,000.95
collateral, $59,940.77 borrowing capacity and health factor ~12.43 after a
5,000 USDC draw — a projection, not a state. The 48 ETH is not locked in the
ERC-6551 accounts and no EWB address read holds it.
