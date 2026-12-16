# Shipped work — EWB WhaleVault V2: contract and wallet architecture

Recorded 2026-12-15 from the repository, read-only. The work is **14 commits
on 15 December** (`184885e..64be22d`), not 12; every line below was checked
against the files it names. Nothing here is deployed, verified on Etherscan, or
tested on a fork, and no figure is invented.

## 1. What was shipped

| Shipped | Where | Commit |
| --- | --- | --- |
| ERC-6551 token-bound account: `token()` from the ERC-1167 footer, a signer, `isValidSigner`, ERC-1271 and `execute` (call only) | `contracts/EWBTokenBoundAccount.sol` | `093eba4` |
| ETH ring-fence around a recorded 630 ETH face: `RING_FENCE_FACE_ETH = 630 ether`, `AboveRingFence`, ETH only | `contracts/EWBRingFence6551.sol` | `42516bd`, `95171af` |
| Holder-only withdrawal: `withdrawLock` pays the token's holder, `msg.sender` only, in ETH; no WETH and no USDC is held or moved | `contracts/EWBRingFence6551.sol:98` | `b232640` |
| Sign-only USDC delegation: EIP-712 `DelegationWithSig` digest and `isValidSignature`; no payable function and none that moves a token | `contracts/EWBSignOnlyUSDC.sol` | `79432ed` |
| Ceiling raised to 10,000 USDC: `VALUE = 10000000000`, the cap itself | `RAISED-PAYLOAD.md`, `EWBSignOnlyUSDC.sol:24` | `64be22d` |
| Compiler settings and Etherscan instructions: solc 0.8.19, optimizer 200, `evm_version = "cancun"` | `foundry.toml`, `ETHERSCAN.md` | `8e6740c` |
| Deployed interface reconstructed, 52 dispatcher selectors and the verification limits | `src/EWBWhaleVaultV2Reconstructed.sol`, `SELECTORS.md`, `VERIFICATION.md` | `9963a94`, `c8fb959` |

## 2. The commits on 15 December

1. `184885e` Start the EWBWhaleVaultV2 interface specification and reconstruction
2. `c8fb959` Record the deployment and the bytecode's own reads, and the verification limits
3. `9963a94` Add the labelled reconstruction and all 52 dispatcher selectors
4. `fdab9ee` Resolve eight more selectors and commit the observed interface
5. `42516bd` Add the ERC-6551 account and the 630 ETH ring-fence around Vault 2
6. `e7b35f1` Say how value becomes ETH in a wallet, and which value is ETH at all
7. `af7d050` Prepare the ERC-6551 steps: what is missing, and what to run in order
8. `95171af` Ring-fence the ETH by the lock tokens only: no WETH, no USDC
9. `b232640` Audit the two ERC-6551 contracts, and pay the lock's ETH to its holder only
10. `a60caa9` Write the Aave route from the ERC-6551 account, in the order it runs
11. `093eba4` Make the account the wallet, with a signer, and the order that avoids the cycle
12. `79432ed` Add the sign-only USDC contract: EIP-712 digest, no token-moving function
13. `8e6740c` Make the contracts Etherscan-ready: settings fixed, and the commands
14. `64be22d` Raise the sign-only payload to the cap: 10,000 USDC

## 3. What is not claimed

- These contracts are **not deployed** and **not Etherscan-verified**: `VERIFICATION.md`
  gives the conditions for a verification, and none is met yet.
- `AUDIT-6551.md` records the findings against the two ERC-6551 contracts, with
  Circle as the intended USDC lender: seizure freezes a lock's ETH without a
  Circle recovery path (H-1), release strands ETH (H-2), a zero owner makes
  `withdrawLock` unreachable (H-3), forced ETH can be misallocated to a
  withdrawing holder (H-4), and Circle's lender entitlement is not represented
  (M-4); they are findings, not fixes, and release remains blocked.
- The 630 ETH is a **recorded face**, not ETH held: it is an ETH-denominated
  recorded value supported by locked minting rights (tiers, face values and
  `lockMintingRights` records), distinct from ETH actually deposited; the V2
  address holds 0 ETH and 0 locks, and the face must not be represented as cash
  collateral, ETH reserves or funds available to Circle.
- See `MINTING-RIGHTS-FACE.md`: the ABI represents the minting-rights lock
  architecture and recorded valuation, while actual ETH backing, deployed
  operation, Circle authorisation and borrowing capacity are separate
  verification requirements.
- Nothing here signs, sends, approves or transfers anything.
