# EWB deployment review — WalletConnect, deployment only

`sign.html` loads the exact unsigned JSON from Actions run 51715834525,
artifact `unsigned-review-only` (17821222594). It checks the SHA-256 of the
entire file against the pinned digest, verifies its commit and transaction
metadata, and checks that both constructor addresses match the pinned wallet.
This is a deployment payload, not a payment, and the digest is a repository
trust anchor, not an independent attestation. The original compiled artifact
is reused; no contract is compiled here.

The static page connects directly to Ballet through WalletConnect using the
existing public Reown project identifier. It requests only
`eth_sendTransaction` and optionally `eth_signTransaction`; it does not request
message signatures. The wallet session must match the pinned beneficiary and
Ethereum Mainnet. The compiled payload is SHA-256 checked before the app
simulates `eth_call` and `eth_estimateGas` at one pinned block, and checks the
wallet's estimated gas balance. Stale simulation results are refreshed before
any approval prompt.

If the WalletConnect session supports `eth_signTransaction`, the returned raw
transaction is parsed and checked against the signer, chain, creation payload,
value, nonce, gas limit, and gas price; it is not broadcast. If sign-only is
unavailable, the separate `eth_sendTransaction` path clearly warns that wallet
approval broadcasts the deployment. There is no automatic fallback, signing,
or broadcast. Wallet or RPC errors fail closed.

The Reown Cloud project must allow the exact published origin
`https://lmay05949-ops.github.io`. A relay WebSocket close with code 3000
(`Unauthorized: origin not allowed`) occurs before the wallet picker or pairing
URI can be shown; this is a project allowlist setting and cannot be bypassed by
frontend code. The app reuses its single initialized provider and times out
failed pairing attempts with the required origin shown in the status message.

Deployment and the requested 10,000 USDC drawdown are separate. This page does
not build or request a drawdown transaction. The adapter's deployment, live
collateral, delegation allowance, borrowing capacity, health factor, and
repayment funding remain unverified; financial HOLD remains active.
