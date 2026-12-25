#!/usr/bin/env bash
# Local authenticated Mainnet fork certification. Read-only: it never deploys,
# signs or broadcasts, and it never proves real funding by itself.
#
# Supply the archive RPC through the environment (never as an argument, never
# committed), e.g.:  read -rs MAINNET_RPC_URL && export MAINNET_RPC_URL
# Optional: LIVE_DELEGATOR, LIVE_DELEGATEE for the live readiness diagnostics.
# Only MAINNET_RPC_URL is used; other variables (e.g. REMOTE_JSON_RPC) are ignored.
set -uo pipefail

cd "$(dirname "$0")/.."

EXPECTED_HASH=6435afc798d47daa60c9d33f932055c2c5a3faa955705c51825f2c81375d61df
FORK_BLOCK_NUMBER=26706000
LOCK_CONTRACT=0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529
OUT=local-certification
export FORK_BLOCK_NUMBER

mkdir -p "$OUT"
rm -f funded-fork-result.json funded-fork-execution.log live-readiness-result.json live-readiness-execution.log

# Remove the credential from any text that is persisted.
redact() {
  local url="${MAINNET_RPC_URL:-}"
  if [[ -n "$url" ]]; then
    awk -v u="$url" 'BEGIN{n=length(u)} {while((i=index($0,u))>0) $0=substr($0,1,i-1) "[REDACTED_RPC]" substr($0,i+n); print}'
  else
    cat
  fi
}

blocked() {
  local reason="$1"
  echo "BLOCKED: $reason" >&2
  echo "Funded Mainnet fork not executed: $reason" > funded-fork-execution.log
  echo "Live Mainnet readiness not executed: $reason" > live-readiness-execution.log
  jq -n --arg reason "$reason" --arg hash "${actual_hash:-unknown}" \
    '{certificationRoute:"local",readinessStatus:"BLOCKED",testStatus:"NOT_RUN",blocker:$reason,originalPayloadSha256:$hash,realFundingVerified:false,financialHold:true,transactionPrepared:"false"}' \
    > "$OUT/local-certification-result.json"
  mv -f funded-fork-execution.log live-readiness-execution.log "$OUT/" 2>/dev/null
  exit 1
}

actual_hash=$(sha256sum unsigned-review.json | awk '{print $1}')
[[ "$actual_hash" == "$EXPECTED_HASH" ]] || blocked "Original unsigned payload hash changed"
[[ -n "${MAINNET_RPC_URL:-}" ]] || blocked "Authorized RPC credential unavailable (set MAINNET_RPC_URL)"

chain=$(cast chain-id --rpc-url "$MAINNET_RPC_URL" 2>/dev/null) && [[ "$chain" == "1" ]] \
  || blocked "Ethereum chain ID validation failed"
cast block "$FORK_BLOCK_NUMBER" --rpc-url "$MAINNET_RPC_URL" >/dev/null 2>&1 \
  && lock_count=$(cast call "$LOCK_CONTRACT" "lockCount()(uint256)" --block "$FORK_BLOCK_NUMBER" --rpc-url "$MAINNET_RPC_URL" 2>/dev/null) \
  || blocked "Pinned archive state validation failed at block $FORK_BLOCK_NUMBER"
echo "Chain ID 1 and historical state verified at block $FORK_BLOCK_NUMBER (lockCount=$lock_count)."

forge test --match-contract EWBFundedDelegatorMainnetFork \
  --fork-url "$MAINNET_RPC_URL" --fork-block-number "$FORK_BLOCK_NUMBER" \
  --use 0.8.26 -vv 2>&1 | redact | tee funded-fork-execution.log
funded_status=${PIPESTATUS[0]}
node scripts/finalize-funded-fork-result.mjs "$funded_status"

forge test --match-contract EWBLiveDrawdownReadinessMainnetFork \
  --fork-url "$MAINNET_RPC_URL" --fork-block-number "$FORK_BLOCK_NUMBER" \
  --use 0.8.26 -vv 2>&1 | redact | tee live-readiness-execution.log
readiness_status=${PIPESTATUS[0]}

for f in funded-fork-result.json funded-fork-execution.log live-readiness-result.json live-readiness-execution.log; do
  [[ -f "$f" ]] && mv -f "$f" "$OUT/$f"
done

# Aave base-currency values use 8 decimals (USD); a 10,000 USDC draw is 10000e8.
jq -n \
  --arg hash "$actual_hash" --argjson funded "$funded_status" --argjson ready "$readiness_status" \
  --slurpfile r "$OUT/live-readiness-result.json" \
  '($r[0] // {}) as $x | {
    certificationRoute: "local",
    githubActionsCertification: "separate; not satisfied by this run",
    originalPayloadSha256: $hash,
    fundedForkExit: $funded,
    readinessExit: $ready,
    readinessStatus: ($x.readinessStatus // "BLOCKED"),
    blocker: ($x.blocker // "readiness result unavailable"),
    liveDelegator: $x.liveDelegator,
    liveDelegatee: $x.liveDelegatee,
    collateralBase: $x.delegatorCollateralBase,
    delegationAllowance: $x.delegationAllowance,
    availableBorrowsBase: $x.delegatorAvailableBorrowsBase,
    delegateeBorrowCap: $x.delegateeBorrowCap,
    drawValueBase: $x.drawValueBase,
    drawdown10kUsdcReady: (($x.readinessStatus // "") == "READY"),
    realFundingVerified: ($x.realFundingVerified // false),
    financialHold: true,
    transactionPrepared: "false"
  }' > "$OUT/local-certification-result.json"

echo "Local certification written to $OUT/ (financial HOLD remains)."
[[ $funded_status -eq 0 && $readiness_status -eq 0 ]]
