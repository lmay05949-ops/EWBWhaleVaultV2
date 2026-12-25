# EWB deployment review — frontend-only, financial HOLD

`sign.html` loads the exact unsigned JSON from Actions run 51715834525,
artifact `unsigned-review-only` (17821222594). It checks the SHA-256 of the
entire file against the pinned digest, verifies its commit and transaction
metadata, and checks that both constructor addresses match the pinned wallet.
This is a deployment payload, not a payment, and the digest is a repository
trust anchor, not an independent attestation. The original compiled artifact
is reused; no contract is compiled here.

The static page talks directly to a public Ethereum JSON-RPC endpoint. It
checks `eth_chainId`, simulates the contract-creation payload with `eth_call`,
and requests `eth_estimateGas`; it has no backend, API secret, wallet
connection, or transaction-submission path. These read-only checks do not
deploy a contract. A Ballet-supported sign-only contract-creation flow has not
been established, so signing, deployment, broadcast, and drawdown remain
disabled. No substitute signature is used.

RPC or CORS errors are surfaced as a HOLD; an unsupported network or failed
simulation never enables signing. Before any financial action, independently
verify the deployed delegatee, live funding, the delegator and allowance,
health factor, transaction-specific simulation, wallet support, and explicit
authorization. Credit funding remains unverified; this review does not lift
financial HOLD.
