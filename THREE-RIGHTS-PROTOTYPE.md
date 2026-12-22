# EWB three-right certificate — fork tests only

No Mainnet deployment, signature, marketplace listing or loan. This parallel prototype leaves the old vault and signing pages unchanged. Do not deploy the test fixtures or reuse legacy signing payloads.

The ERC-721 certificate (ID 1) is initially minted only to 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf. ERC-6551 supplies its separate account, not a wallet registration service. A fresh dedicated account implementation controls only new account addresses. Neither existing accounts nor other accounts created with other salts or implementations are retroactively restricted. Do not fund these accounts. The certificate account is blocked while active, including in custody. After release the retired certificate stays with Ballet to preserve account ownership. No financial redemption or liquidation right is implemented.

The only parent IDs are 9332, 9246 and 8949. The vault requires the actual collection to acknowledge an exclusive encumbrance for each, linked to this issuer, certificate and ledger. Registry flags and a user-provided attestation alone do not suffice. The collection must independently authorize the issuer, prevent competing claims and parent transfers, restrict every exercise path and safely undo the restrictions on release. Interface responses alone cannot prove these semantics. Verify the collection implementation and upgrade governance independently. A collection without the hooks cannot use this prototype.

An immutable facility and custodian must be independently vetted. The facility must bind this specific issuer, custody, terms and USDC obligation, forbid further draws on closure and include accrued interest and all fees. Closure and zero debt alone cannot release before 730 days or while the certificate is in custody. Loss of the ledger, collection hooks or escrow return path could block release indefinitely. No emergency release, default recovery, or dispute process is provided. Issuance and transfer to the custodian require valid oracle reads. Expiry stops new placement but does not remove restrictions on overdue rights. The 652 ETH face is configured, not an appraisal. This restricted transfer path does not demonstrate marketplace compatibility.

## Run
forge test --match-contract ThreeRightsLocal -vv
With FORK_RPC_URL and FORK_BLOCK_NUMBER set to an Ethereum archive endpoint and block:
forge test --match-contract ThreeRightsFork -vvv

The negative fork test uses the actual collection, real registry and feed and a simulated facility. It expects no issuance. The positive fork test explicitly substitutes a test collection and simulated facility, retaining the real registry and feed. Local tests use fixtures throughout. All impersonation is simulation only. OpenZeppelin Contracts v4.9.6 source dependencies and license are under contracts/rights/oz.
