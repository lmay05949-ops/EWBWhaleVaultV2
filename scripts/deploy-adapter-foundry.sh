#!/usr/bin/env bash
# Single-contract Foundry deployment + Etherscan verification for
# EWBLienSettlementAdapter only. Uses a separate funded deployer wallet (not
# Ballet); the constructor sets owner = Ballet and provider_ = Ballet.
# Writes deploy/live-adapter.json with the live address, tx hash, owner check
# and Etherscan links.
#
# Required env: RPC_URL, DEPLOYER_PRIVATE_KEY.
# Optional env: ETHERSCAN_API_KEY (verifies source on Etherscan when present).
# Last call re-run: deploys EWBLienSettlementAdapter only (provider_ = Ballet).
set -euo pipefail

BALLET="0xc82A59594560A3010F336ebe2e9CC4794DCD46cf"
for var in RPC_URL DEPLOYER_PRIVATE_KEY; do
  test -n "${!var:-}" || { echo "FAIL_CLOSED: $var is missing"; exit 1; }
done

CHAIN=$(cast chain-id --rpc-url "$RPC_URL")
test "$CHAIN" = "1" || { echo "FAIL_CLOSED: chain id $CHAIN is not 1"; exit 1; }
DEPLOYER=$(cast wallet address --private-key "$DEPLOYER_PRIVATE_KEY")
echo "deployer: $DEPLOYER (owner will be Ballet $BALLET)"

mkdir -p deploy/live
forge create contracts/EWBLienSettlementAdapter.sol:EWBLienSettlementAdapter \
  --rpc-url "$RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" --broadcast \
  --constructor-args "$BALLET" --json \
  | tee deploy/live/adapter-create.json

ADDR=$(python3 -c 'import json;print(json.load(open("deploy/live/adapter-create.json"))["deployedTo"])')
TX=$(python3 -c 'import json;print(json.load(open("deploy/live/adapter-create.json"))["transactionHash"])')
OWNER=$(cast call "$ADDR" "owner()(address)" --rpc-url "$RPC_URL")
test "${OWNER,,}" = "${BALLET,,}" || { echo "FAIL_CLOSED: owner() is $OWNER, not Ballet"; exit 1; }
CODE=$(cast code "$ADDR" --rpc-url "$RPC_URL")
BYTES=$(( (${#CODE} - 2) / 2 ))
PROVIDER=$(cast call "$ADDR" "provider()(address)" --rpc-url "$RPC_URL")

VERIFIED=false
if [ -n "${ETHERSCAN_API_KEY:-}" ]; then
  ARGS=$(cast abi-encode "constructor(address)" "$BALLET")
  if forge verify-contract --chain mainnet --watch --constructor-args "$ARGS" \
    --etherscan-api-key "$ETHERSCAN_API_KEY" "$ADDR" \
    contracts/EWBLienSettlementAdapter.sol:EWBLienSettlementAdapter; then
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
