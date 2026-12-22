# EWB three-right certificate — fork tests only

No Mainnet deployment, signature, marketplace listing or loan. This parallel prototype leaves the old vault and signing pages unchanged. Do not deploy the test fixtures or reuse legacy signing payloads.

The ERC-721 certificate (ID 1) is initially minted only to 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf. ERC-6551 supplies its separate account, not a wallet registration service. A fresh dedicated account implementation controls only new account addresses. Neither existing accounts nor other accounts created with other salts or implementations are retroactively restricted. Do not fund these accounts. The certificate account is blocked while active, including in custody. After release the retired certificate stays with Ballet to preserve account ownership. No financial redemption or liquidation right is implemented.

The only parent IDs are 9332, 9246 and 8949. The vault requires the actual collection to acknowledge an exclusive encumbrance for each, linked to this issuer, certificate and ledger. Registry flags and a user-provided attestation alone do not suffice. The collection must independently authorize the issuer, prevent competing claims and parent transfers, restrict every exercise path and safely undo the restrictions on release. Interface responses alone cannot prove these semantics. Verify the collection implementation and upgrade governance independently. A collection without the hooks cannot use this prototype.

An immutable facility and custodian must be independently vetted. The facility must bind this specific issuer, custody, terms and USDC obligation, forbid further draws on closure and include accrued interest and all fees. Closure and zero debt alone cannot release before 730 days or while the certificate is in custody. Loss of the ledger, collection hooks or escrow return path could block release indefinitely. Default accounting does not execute asset recovery. No emergency release or dispute process is provided. Issuance and transfer to the custodian require valid oracle reads. Expiry stops new placement but does not remove restrictions on overdue rights. The 652 ETH face is configured, not an appraisal. This restricted transfer path does not demonstrate marketplace compatibility.

## Run
forge test --match-contract "Local|DeedLimit" -vv
With FORK_RPC_URL and FORK_BLOCK_NUMBER set to an Ethereum archive endpoint and block:
forge test --match-contract ThreeRightsFork -vvv

The negative fork test uses the actual collection, real registry and feed and a simulated facility. It expects no issuance. The positive fork test explicitly substitutes a test collection and simulated facility, retaining the real registry and feed. Local tests use fixtures throughout. All impersonation is simulation only. OpenZeppelin Contracts v4.9.6 source dependencies and license are under contracts/rights/oz.

## Default-only clause for dedicated ERC-6551 accounts

Based on SIGN-OFF-BRIEF.md, contracts/EWBWhaleVaultLifecycle.sol (recordDefault, recordRecovery and claimAccountLien), contracts/EWBCreditBridge.sol (markDefault) and contracts/EWBTokenBoundAccount.sol (claimLien). The old owner's liquidateLock flag is insufficient. The original native-ETH lien pays from a funded account and is excluded from this no-deposit version.

Ballet binds the contractual maturity and three positive recovery limits in USDC base units, in order 9332, 9246, 8949. The fixture amounts and date are test data only. Before any real financing the lender must independently verify those terms and the facility must bind them. The facility alone can record one shared default after the due time on an open, unpaid, flagged loan in custody. Each restricted account records the same reference. Never add three copies of the debt. No price change or time passage alone triggers recovery.

Only completed, uniquely referenced, facility-reported recoveries for Ballet are recorded. Per-right USDC limits replace the native-ETH lien cap. Cumulative recognition cannot exceed the lower of the default balance and sum of limits. Balance must fall by the amount recorded. Excess claims revert. A write-off cannot substitute for verified final payment. The facility must preserve write-off history, exclude further draws, authenticate actual receipts and never count the same proceeds twice. These are trusted external inputs, not proofs of on-chain payment. No live provider for this interface is configured.

This is accounting only. No transfer, foreclosure, collateral sale, withdrawal, settlement reserve access or authority to seize parent NFTs is added. The existing bridge does not implement these new callbacks. The real collection must still implement and enforce the restriction. The test with a replacement collection and simulated facility is not proof of recoverability.

## Limited recourse accounting for the deed schedule

The proposed limit covers just the deed interests linked to collection IDs 9332, 9246 and 8949. Each interest is counted once. The parent NFTs, other IDs, unrelated token-bound balances, reserve and wallet assets are excluded. No shortfall collection mechanism is granted. Any legal agreement must independently specify limited recourse and define how to close a shortfall. The current release rule still requires verified payment in full.

lockAndMint now accepts one nonzero bytes32 document digest. Use a verified final schedule binding chain, collection, issuer, the three IDs and agreed rights. The code stores the digest but cannot validate ownership of the rights, document content, signatures or legal effect. All test digests, amounts and maturity intervals are synthetic.

The accounting ceiling is the unpaid default amount capped by the sum of each agreed right limit clipped to 315, 315 and 22 ETH respectively at default. Each subsequent record also checks the cumulative right and aggregate amounts against the then-current ETH/USD conversion. USD is expressed in six-decimal USDC units under a par assumption. These configured ceilings are not appraisals or proof of realizable value. The prototype trusts the configured oracle implementation and payment data. A later price fall cannot reverse amounts already recorded.

Run forge test --match-contract AuthorityRead -vv for the read-only fork observations. Specific approval checks do not enumerate operator approvals. Empty standard proxy slots or missing getters are not definitive proof of immutability or absence of other controllers.
