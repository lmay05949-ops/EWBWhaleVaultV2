#!/usr/bin/env bash
# Single-contract Foundry deployment + Etherscan verification for
# EWBLienSettlementAdapter only. Constructor: provider_ = Ballet; owner = Ballet.
# The deployment transaction is built as initcode (creation bytecode from
# forge inspect + cast abi-encode constructor call) and sent with
# `cast send --create`, then the source is verified with `forge verify-contract`
# when ETHERSCAN_API_KEY is set. Writes deploy/live-adapter.json with the live
# address, tx hash, owner/provider checks and Etherscan links.
#
# Required env: RPC_URL, DEPLOYER_PRIVATE_KEY.
# Optional env: ETHERSCAN_API_KEY (verifies source on Etherscan when present),
# DEPLOYER_SOURCE (when "ephemeral-in-runner", leftover ETH is swept back to
# Ballet after the deploy).
# Last call re-run: deploys EWBLienSettlementAdapter only (provider_ = Ballet).
set -euo pipefail

BALLET="0xc82A59594560A3010F336ebe2e9CC4794DCD46cf"
TARGET="contracts/EWBLienSettlementAdapter.sol:EWBLienSettlementAdapter"
for var in RPC_URL DEPLOYER_PRIVATE_KEY; do
  test -n "${!var:-}" || { echo "FAIL_CLOSED: $var is missing"; exit 1; }
done

CHAIN=$(cast chain-id --rpc-url "$RPC_URL")
test "$CHAIN" = "1" || { echo "FAIL_CLOSED: chain id $CHAIN is not 1"; exit 1; }
DEPLOYER=$(cast wallet address --private-key "$DEPLOYER_PRIVATE_KEY")
echo "deployer: $DEPLOYER (owner will be Ballet $BALLET)"

BYTECODE=$(forge inspect "$TARGET" bytecode)
ARGS=$(cast abi-encode "constructor(address)" "$BALLET")
test "${BYTECODE:0:2}" = "0x" || { echo "FAIL_CLOSED: forge inspect bytecode is not hex"; exit 1; }
INITCODE="${BYTECODE}${ARGS#0x}"
echo "initcode bytes: $(( (${#INITCODE} - 2) / 2 ))"

mkdir -p deploy/live
cast send --create "$INITCODE" --rpc-url "$RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" \
  --json > deploy/live/adapter-create.json

ADDR=$(python3 -c 'import json;d=json.load(open("deploy/live/adapter-create.json"));print(d.get("contractAddress") or d.get("deployedTo") or "")')
TX=$(python3 -c 'import json;d=json.load(open("deploy/live/adapter-create.json"));print(d.get("transactionHash") or "")')
STATUS=$(python3 -c 'import json;d=json.load(open("deploy/live/adapter-create.json"));print(d.get("status") or "")')
test -n "$ADDR" && test -n "$TX" || { echo "FAIL_CLOSED: no contract address or tx hash in the receipt"; exit 1; }
case "$STATUS" in 0x1|1|"") ;; *) echo "FAIL_CLOSED: deployment receipt status $STATUS"; exit 1 ;; esac
echo "deployed: $ADDR tx: $TX"

OWNER=$(cast call "$ADDR" "owner()(address)" --rpc-url "$RPC_URL")
test "${OWNER,,}" = "${BALLET,,}" || { echo "FAIL_CLOSED: owner() is $OWNER, not Ballet"; exit 1; }
CODE=$(cast code "$ADDR" --rpc-url "$RPC_URL")
BYTES=$(( (${#CODE} - 2) / 2 ))
PROVIDER=$(cast call "$ADDR" "provider()(address)" --rpc-url "$RPC_URL")
test "${PROVIDER,,}" = "${BALLET,,}" || { echo "FAIL_CLOSED: provider() is $PROVIDER, not Ballet"; exit 1; }

VERIFIED=false
if [ -n "${ETHERSCAN_API_KEY:-}" ]; then
  if forge verify-contract --chain mainnet --watch --etherscan-api-key "$ETHERSCAN_API_KEY" \
    "$ADDR" "$TARGET" --constructor-args "$ARGS"; then
    VERIFIED=true
  else
    echo "WARN: Etherscan verification failed; re-run the Etherscan verify workflow with adapter=$ADDR"
  fi
else
  echo "ETHERSCAN_API_KEY not set; deployed without verification (run the Etherscan verify workflow with adapter=$ADDR)"
fi

python3 - "$ADDR" "$TX" "$OWNER" "$PROVIDER" "$BYTES" "$DEPLOYER" "$VERIFIED" "${DEPLOYER_SOURCE:-}" <<'PY'
import json, pathlib, sys
addr, tx, owner, provider, size, deployer, verified, source = sys.argv[1:9]
verified = verified == "true"
record = {
    "status": "DEPLOYED_AND_VERIFIED_AWAITING_BALLET_BIND" if verified else "DEPLOYED_AWAITING_VERIFICATION_AND_BALLET_BIND",
    "chainId": 1,
    "contract": "EWBLienSettlementAdapter",
    "deployer": deployer,
    "deployerKeySource": source,
    "address": addr,
    "deploymentTransactionHash": tx,
    "owner": owner,
    "provider": provider,
    "runtimeBytecodeBytes": int(size),
    "etherscanVerified": verified,
    "etherscan": {
        "code": "https://etherscan.io/address/" + addr + "#code",
        "read": "https://etherscan.io/address/" + addr + "#readContract",
        "write": "https://etherscan.io/address/" + addr + "#writeContract",
        "tx": "https://etherscan.io/tx/" + tx,
    },
    "nextOwnerSteps": [
        "Etherscan Write Contract: bindDeed(deedId, expiry)",
        "provider: WETH approve Pool, Pool.supply(WETH, collateral, provider, 0), setUserEMode(0), WETH_DEBT.approveDelegation(adapter, amount)",
        "Etherscan Write Contract (Ballet): drawUSDC(amountWad, minUsdcOut, deadline) - cap 20 WETH",
    ],
}
pathlib.Path("deploy/live-adapter.json").write_text(json.dumps(record, indent=2) + "\n")
print(json.dumps(record["etherscan"], indent=2))
PY

if [ "${DEPLOYER_SOURCE:-}" = "ephemeral-in-runner" ]; then
  BAL=$(cast balance "$DEPLOYER" --rpc-url "$RPC_URL")
  GP=$(cast gas-price --rpc-url "$RPC_URL" 2>/dev/null || echo 3000000000)
  SWEEP=$(python3 - "$BAL" "$GP" <<'PY'
import sys
bal, gp = int(sys.argv[1]), int(sys.argv[2])
fee = 30000 * gp
left = bal - fee
print(left if left > 0 else 0)
PY
  )
  if [ "$SWEEP" -gt 0 ]; then
    echo "sweeping leftover $SWEEP wei back to Ballet"
    cast send "$BALLET" --value "$SWEEP" --rpc-url "$RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" --json \
      > deploy/live/ephemeral-sweep.json || echo "WARN: sweep of leftover ETH to Ballet failed"
  fi
fi
