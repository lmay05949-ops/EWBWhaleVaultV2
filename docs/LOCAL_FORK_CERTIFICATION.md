# Local funded-fork certification

An alternative to the GitHub Actions workflow
(`.github/workflows/funded-delegator-mainnet-fork.yml`, which is unchanged) for
when the `MAINNET_RPC_URL` Actions secret cannot be managed. It does not remove
the need for an authorized archive RPC or real lender funding.

```bash
read -rs MAINNET_RPC_URL && export MAINNET_RPC_URL   # Alchemy/archive HTTPS URL
export LIVE_DELEGATOR=0x...  LIVE_DELEGATEE=0x...    # optional, for live readiness
scripts/run-local-funded-fork.sh
```

The script only reads `MAINNET_RPC_URL`; `REMOTE_JSON_RPC` and other variables
are ignored. It stops with `BLOCKED` (exit 1) if the credential is missing, the
payload hash differs from
`6435afc798d47daa60c9d33f932055c2c5a3faa955705c51825f2c81375d61df`, the chain
ID is not 1, or block 26706000 state is unavailable.

Otherwise it runs `EWBFundedDelegatorMainnetFork` and
`EWBLiveDrawdownReadinessMainnetFork` (`--use 0.8.26`, pinned to block
26706000) and writes to `local-certification/`:

- `funded-fork-result.json`, `live-readiness-result.json` and both execution logs
  (the RPC URL is redacted from logs)
- `local-certification-result.json`: collateral, delegation allowance, available
  borrows, borrow cap and 10,000 USDC drawdown readiness

Local results are labelled `certificationRoute: "local"` and do not count as
GitHub Actions certification. The script never deploys, signs or broadcasts, and
`financialHold` stays `true` until real funding and authorization are verified
on chain. Fork-test funding is simulated and is not live credit.
