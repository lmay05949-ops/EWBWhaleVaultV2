# EWB deployment review — financial HOLD

`sign.html` automatically loads the exact unsigned JSON from Actions run
51715834525, artifact `unsigned-review-only` (17821222594). It checks the
SHA-256 of the entire file against the pinned digest and verifies its commit
and transaction metadata. This is a deployment payload, not a payment, and
the digest is a repository trust anchor, not an independent attestation.
The original compiled artifact is reused; no contract is compiled here.

The simulation endpoint is deliberately disabled: GitHub Pages cannot execute
the Cloudflare Pages function, and an authenticated, abuse-resistant Tenderly
backend has not been configured. Never put Tenderly credentials in this site.
Ballet advertises WalletConnect support, but support for the required sign-only
contract-creation transaction has not been established. Signing, deployment,
broadcast and drawdown remain disabled; no substitute signature is used.

Before any financial action, independently verify live funding, the delegator
and allowance, health factor, transaction-specific simulation, wallet support,
and explicit authorization. This review does not lift financial HOLD.
