#!/usr/bin/env bash
# Production deployment + Etherscan verification of the wrapper route with
# Foundry. Runs only when the owner invokes it (workflow deploy-and-verify.yml
# with DEPLOY_ENABLED=true or manual dispatch, or locally with the owner's key).
# Deploys the four deed/wrapper contracts, wires the deed in the exact payload
# order, verifies every contract on Etherscan with forge create --verify, reads
# the result back and writes deploy/live-deployment.json with Etherscan links.
#
# Required env: RPC_URL, PRIVATE_KEY (authorised Ballet signer),
# ETHERSCAN_API_KEY. Optional: PROVIDER (defaults to Ballet), ORACLE.
set -euo pipefail

BALLET="0xc82A59594560A3010F336ebe2e9CC4794DCD46cf"
ORACLE="${ORACLE:-0x5a82a37899219f58cBd21D7F1873554eb5A21bEe}"
PROVIDER="${PROVIDER:-$BALLET}"
COLLECTION="0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4"
REGISTRY="0x000000006551c19487814612e58FE06813775758"
DEED_ID="0x0f33fe0857a45ce51343d69f5d8e7f91cf598bf3218722ff56fd2f2937eb24af"
PURPOSE="EWB minting-rights deed: unminted rights 761 and 871, 315 ETH each, 630 ETH combined, 730 days"
ZERO_SALT="0x0000000000000000000000000000000000000000000000000000000000000000"
CAP="315000000000000000000"

for var in RPC_URL PRIVATE_KEY ETHERSCAN_API_KEY; do
  test -n "${!var:-}" || { echo "FAIL_CLOSED: $var is missing"; exit 1; }
done

CHAIN=$(cast chain-id --rpc-url "$RPC_URL")
test "$CHAIN" = "1" || { echo "FAIL_CLOSED: chain id $CHAIN is not Ethereum Mainnet"; exit 1; }
SENDER=$(cast wallet address --private-key "$PRIVATE_KEY")
test "${SENDER,,}" = "${BALLET,,}" || { echo "FAIL_CLOSED: signer $SENDER is not Ballet $BALLET"; exit 1; }

mkdir -p deploy/live

deploy_contract() {
  local name="$1" target="$2"
  shift 2
  local out
  if [ "$#" -gt 0 ]; then
    out=$(forge create "$target" --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" --broadcast --verify --etherscan-api-key "$ETHERSCAN_API_KEY" --constructor-args "$@" --json)
  else
    out=$(forge create "$target" --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" --broadcast --verify --etherscan-api-key "$ETHERSCAN_API_KEY" --json)
  fi
  echo "$out" > "deploy/live/${name}.json"
  python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["deployedTo"])' "deploy/live/${name}.json" > "deploy/live/${name}.address"
  echo "$name deployed at $(cat "deploy/live/${name}.address")"
}

send_tx() {
  local label="$1" to="$2" sig="$3"
  shift 3
  cast send "$to" "$sig" "$@" --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" --json > "deploy/live/${label}.json"
  echo "$label: $(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["transactionHash"])' "deploy/live/${label}.json")"
}

# 1-3: deed contracts.
deploy_contract EWBUnmintedDeedAccount contracts/EWBUnmintedDeedAccount.sol:EWBUnmintedDeedAccount
IMPL=$(cat deploy/live/EWBUnmintedDeedAccount.address)
deploy_contract EWBUnmintedRightsVault contracts/EWBUnmintedRightsVault.sol:EWBUnmintedRightsVault "$ORACLE"
VAULT=$(cat deploy/live/EWBUnmintedRightsVault.address)
deploy_contract EWBMintingRightsAuthority contracts/EWBMintingRightsAuthority.sol:EWBMintingRightsAuthority "$IMPL" "$VAULT"
AUTH=$(cat deploy/live/EWBMintingRightsAuthority.address)

# 4-5: ERC-6551 accounts through the canonical registry.
send_tx account761-create "$REGISTRY" "createAccount(address,bytes32,uint256,address,uint256)" "$IMPL" "$ZERO_SALT" 1 "$COLLECTION" 761
send_tx account871-create "$REGISTRY" "createAccount(address,bytes32,uint256,address,uint256)" "$IMPL" "$ZERO_SALT" 1 "$COLLECTION" 871
ACCOUNT761=$(cast call "$REGISTRY" "account(address,bytes32,uint256,address,uint256)(address)" "$IMPL" "$ZERO_SALT" 1 "$COLLECTION" 761 --rpc-url "$RPC_URL")
ACCOUNT871=$(cast call "$REGISTRY" "account(address,bytes32,uint256,address,uint256)(address)" "$IMPL" "$ZERO_SALT" 1 "$COLLECTION" 871 --rpc-url "$RPC_URL")

# 6-15: deed approvals, roles, vault lock, bind.
send_tx setImplementationApproval "$AUTH" "setImplementationApproval(address,bool)" "$IMPL" true
send_tx setAuthority761 "$AUTH" "setAuthority(uint256)" 761
send_tx setAuthority871 "$AUTH" "setAuthority(uint256)" 871
send_tx configureDeedRole761 "$ACCOUNT761" "configureDeedRole(address,address)" "$AUTH" "$BALLET"
send_tx configureDeedRole871 "$ACCOUNT871" "configureDeedRole(address,address)" "$AUTH" "$BALLET"
send_tx setDeedAuthority "$VAULT" "setDeedAuthority(address)" "$AUTH"
EXPIRES=$(( $(date +%s) + 790 * 86400 ))
send_tx lockDeedRights "$VAULT" "lockDeedRights(uint256[],string,uint256)" "[761,871]" "$PURPOSE" "$EXPIRES"
send_tx approveDeed761 "$AUTH" "approveDeedByController(bytes32,uint256)" "$DEED_ID" 761
send_tx approveDeed871 "$AUTH" "approveDeedByController(bytes32,uint256)" "$DEED_ID" 871
send_tx bindLock "$AUTH" "bindLock(uint256,bytes32)" 1 "$DEED_ID"

# 16: the wrapper, with provider, implementation and authority.
deploy_contract EWBAaveDrawdownBridge contracts/EWBAaveDrawdownBridge.sol:EWBAaveDrawdownBridge "$PROVIDER" "$IMPL" "$AUTH"
BRIDGE=$(cat deploy/live/EWBAaveDrawdownBridge.address)

# 17-19: recorder and the 315 WETH cap (half the 630 ETH deed face).
send_tx setRecorder "$AUTH" "setRecorder(address)" "$BRIDGE"
send_tx setFacilityCap "$AUTH" "setFacilityCap(uint256)" "$CAP"
send_tx setLifetimeCap "$BRIDGE" "setLifetimeCap(uint256)" "$CAP"

# Read back the binding, authority and Aave-facing state.
ENFORCED=$(cast call "$AUTH" "enforced(uint256)(bool)" "$(date +%s)" --rpc-url "$RPC_URL")
RECORDER=$(cast call "$AUTH" "recorder()(address)" --rpc-url "$RPC_URL")
FACILITY_CAP=$(cast call "$AUTH" "facilityCapWeth()(uint256)" --rpc-url "$RPC_URL")
LOCKED761=$(cast call "$VAULT" "isMintingRightLocked(uint256)(bool)" 761 --rpc-url "$RPC_URL")
LOCKED871=$(cast call "$VAULT" "isMintingRightLocked(uint256)(bool)" 871 --rpc-url "$RPC_URL")

python3 - "$IMPL" "$VAULT" "$AUTH" "$BRIDGE" "$ACCOUNT761" "$ACCOUNT871" "$PROVIDER" "$ENFORCED" "$RECORDER" "$FACILITY_CAP" "$LOCKED761" "$LOCKED871" "$EXPIRES" <<'PY'
import json, pathlib, sys
impl, vault, auth, bridge, a761, a871, provider, enforced, recorder, cap, l761, l871, expires = sys.argv[1:14]
def txhash(name):
    p = pathlib.Path("deploy/live") / (name + ".json")
    if not p.exists():
        return None
    return json.loads(p.read_text()).get("transactionHash")
creates = {k: json.loads((pathlib.Path("deploy/live") / (k + ".json")).read_text()) for k in ("EWBUnmintedDeedAccount", "EWBUnmintedRightsVault", "EWBMintingRightsAuthority", "EWBAaveDrawdownBridge")}
record = {
    "status": "DEPLOYED_AND_VERIFIED_AWAITING_FUNDING_AND_OWNER_DRAW_AUTHORIZATION",
    "chainId": 1,
    "financialStatus": "HOLD_ACTIVE",
    "owner": "0xc82A59594560A3010F336ebe2e9CC4794DCD46cf",
    "implementation": impl,
    "vault": vault,
    "authority": auth,
    "bridge": bridge,
    "provider": provider,
    "account761": a761,
    "account871": a871,
    "etherscan": {
        "implementation": "https://etherscan.io/address/" + impl + "#code",
        "vault": "https://etherscan.io/address/" + vault + "#code",
        "authority": "https://etherscan.io/address/" + auth + "#code",
        "bridge": "https://etherscan.io/address/" + bridge + "#code",
        "bridgeWrite": "https://etherscan.io/address/" + bridge + "#writeContract",
    },
    "creationTransactions": {k: {"transactionHash": v.get("transactionHash"), "deployedTo": v.get("deployedTo")} for k, v in creates.items()},
    "configurationTransactions": {
        k: txhash(k) for k in (
            "account761-create", "account871-create", "setImplementationApproval", "setAuthority761",
            "setAuthority871", "configureDeedRole761", "configureDeedRole871", "setDeedAuthority",
            "lockDeedRights", "approveDeed761", "approveDeed871", "bindLock", "setRecorder",
            "setFacilityCap", "setLifetimeCap",
        )
    },
    "readBack": {
        "deedLockExpiresAt": expires,
        "enforced": enforced.strip(),
        "recorder": recorder.strip(),
        "facilityCapWeth": cap.strip(),
        "isMintingRightLocked761": l761.strip(),
        "isMintingRightLocked871": l871.strip(),
    },
    "remainingOwnerSteps": [
        "fund the provider with 800 WETH and run the Aave setup: WETH.approve(Pool, 800 WETH), Pool.supply(WETH, 800 WETH, provider, 0), Pool.setUserEMode(0), WETH_DEBT.approveDelegation(bridge, 315 WETH)",
        "sign stage 1: bridge.setDrawLimit(6.18 WETH), bridge.drawUSDC(6.18 WETH, 10000000000, deadline)",
        "verify Ballet USDC increased by at least 10,000, drawnWeth == 6.18 WETH, health factor >= 2.0",
        "sign stages 2 and 3 only after verification of the prior stage",
    ],
    "note": "Deployment and verification do not establish funded borrowing capacity; financial HOLD remains until collateral is funded and the owner authorizes a draw.",
}
pathlib.Path("deploy/live-deployment.json").write_text(json.dumps(record, indent=2) + "\n")
print(json.dumps(record["etherscan"], indent=2))
PY
