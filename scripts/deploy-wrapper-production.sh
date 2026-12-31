#!/usr/bin/env bash
# Production infrastructure deployment with a separate deployment wallet, then
# Etherscan verification. The deployment wallet (any authorised, funded wallet,
# not Ballet) deploys the four contracts and creates the two ERC-6551 accounts,
# verifies every contract on Etherscan with forge create --verify, checks that
# Ballet holds ownership, and writes:
#   deploy/live-deployment.json          — addresses, tx hashes, Etherscan links
#   deploy/live-wiring-unsigned-txs.json — the owner-only wiring calls for Ballet
#   deploy/live/broadcast.log            — full Foundry broadcast log
# Ownership of every contract is assigned to Ballet by the constructors; the
# owner-only wiring calls (approvals, roles, lock, bind, recorder, caps) are
# left for Ballet to sign in Etherscan.
#
# Required env: RPC_URL, DEPLOYER_PRIVATE_KEY (production deployment wallet),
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

for var in RPC_URL DEPLOYER_PRIVATE_KEY ETHERSCAN_API_KEY; do
  test -n "${!var:-}" || { echo "FAIL_CLOSED: $var is missing"; exit 1; }
done

CHAIN=$(cast chain-id --rpc-url "$RPC_URL")
test "$CHAIN" = "1" || { echo "FAIL_CLOSED: chain id $CHAIN is not Ethereum Mainnet"; exit 1; }
DEPLOYER=$(cast wallet address --private-key "$DEPLOYER_PRIVATE_KEY")
test -n "$DEPLOYER" || { echo "FAIL_CLOSED: deployment wallet address is empty"; exit 1; }

mkdir -p deploy/live
exec > >(tee deploy/live/broadcast.log) 2>&1

deploy_contract() {
  local name="$1" target="$2"
  shift 2
  local out
  if [ "$#" -gt 0 ]; then
    out=$(forge create "$target" --rpc-url "$RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" --broadcast --verify --etherscan-api-key "$ETHERSCAN_API_KEY" --constructor-args "$@" --json)
  else
    out=$(forge create "$target" --rpc-url "$RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" --broadcast --verify --etherscan-api-key "$ETHERSCAN_API_KEY" --json)
  fi
  echo "$out" > "deploy/live/${name}.json"
  python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["deployedTo"])' "deploy/live/${name}.json" > "deploy/live/${name}.address"
  echo "$name deployed at $(cat "deploy/live/${name}.address")"
}

send_create() {
  local label="$1" to="$2" sig="$3"
  shift 3
  cast send "$to" "$sig" "$@" --rpc-url "$RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" --json > "deploy/live/${label}.json"
  echo "$label: $(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["transactionHash"])' "deploy/live/${label}.json")"
}

echo "deployment wallet: $DEPLOYER (owner is Ballet $BALLET)"

# The deployment wallet deploys the four contracts; constructors set Ballet as
# owner / controller / beneficiary, independent of msg.sender.
deploy_contract EWBUnmintedDeedAccount contracts/EWBUnmintedDeedAccount.sol:EWBUnmintedDeedAccount
IMPL=$(cat deploy/live/EWBUnmintedDeedAccount.address)
deploy_contract EWBUnmintedRightsVault contracts/EWBUnmintedRightsVault.sol:EWBUnmintedRightsVault "$ORACLE"
VAULT=$(cat deploy/live/EWBUnmintedRightsVault.address)
deploy_contract EWBMintingRightsAuthority contracts/EWBMintingRightsAuthority.sol:EWBMintingRightsAuthority "$IMPL" "$VAULT"
AUTH=$(cat deploy/live/EWBMintingRightsAuthority.address)
deploy_contract EWBAaveDrawdownBridge contracts/EWBAaveDrawdownBridge.sol:EWBAaveDrawdownBridge "$PROVIDER" "$IMPL" "$AUTH"
BRIDGE=$(cat deploy/live/EWBAaveDrawdownBridge.address)

# ERC-6551 accounts are permissionless to create through the registry.
send_create account761-create "$REGISTRY" "createAccount(address,bytes32,uint256,address,uint256)" "$IMPL" "$ZERO_SALT" 1 "$COLLECTION" 761
send_create account871-create "$REGISTRY" "createAccount(address,bytes32,uint256,address,uint256)" "$IMPL" "$ZERO_SALT" 1 "$COLLECTION" 871
ACCOUNT761=$(cast call "$REGISTRY" "account(address,bytes32,uint256,address,uint256)(address)" "$IMPL" "$ZERO_SALT" 1 "$COLLECTION" 761 --rpc-url "$RPC_URL")
ACCOUNT871=$(cast call "$REGISTRY" "account(address,bytes32,uint256,address,uint256)(address)" "$IMPL" "$ZERO_SALT" 1 "$COLLECTION" 871 --rpc-url "$RPC_URL")

# Confirm Ballet holds ownership on what was deployed.
OWNER_VAULT=$(cast call "$VAULT" "owner()(address)" --rpc-url "$RPC_URL")
OWNER_AUTH=$(cast call "$AUTH" "owner()(address)" --rpc-url "$RPC_URL")
OWNER_BRIDGE=$(cast call "$BRIDGE" "owner()(address)" --rpc-url "$RPC_URL")
test "${OWNER_VAULT,,}" = "${BALLET,,}" || { echo "FAIL: vault owner $OWNER_VAULT"; exit 1; }
test "${OWNER_AUTH,,}" = "${BALLET,,}" || { echo "FAIL: authority owner $OWNER_AUTH"; exit 1; }
test "${OWNER_BRIDGE,,}" = "${BALLET,,}" || { echo "FAIL: bridge owner $OWNER_BRIDGE"; exit 1; }

# Build the owner-only wiring calls for Ballet (external signing, Etherscan).
EXPIRES=$(( $(date +%s) + 790 * 86400 ))
W1=$(cast calldata "setImplementationApproval(address,bool)" "$IMPL" true)
W2=$(cast calldata "setAuthority(uint256)" 761)
W3=$(cast calldata "setAuthority(uint256)" 871)
W4=$(cast calldata "configureDeedRole(address,address)" "$AUTH" "$BALLET")
W5=$(cast calldata "configureDeedRole(address,address)" "$AUTH" "$BALLET")
W6=$(cast calldata "setDeedAuthority(address)" "$AUTH")
W7=$(cast calldata "lockDeedRights(uint256[],string,uint256)" "[761,871]" "$PURPOSE" "$EXPIRES")
W8=$(cast calldata "approveDeedByController(bytes32,uint256)" "$DEED_ID" 761)
W9=$(cast calldata "approveDeedByController(bytes32,uint256)" "$DEED_ID" 871)
W10=$(cast calldata "bindLock(uint256,bytes32)" 1 "$DEED_ID")
W11=$(cast calldata "setRecorder(address)" "$BRIDGE")
W12=$(cast calldata "setFacilityCap(uint256)" "$CAP")
W13=$(cast calldata "setLifetimeCap(uint256)" "$CAP")

python3 - "$IMPL" "$VAULT" "$AUTH" "$BRIDGE" "$ACCOUNT761" "$ACCOUNT871" "$PROVIDER" "$DEPLOYER" \
  "$W1" "$W2" "$W3" "$W4" "$W5" "$W6" "$W7" "$W8" "$W9" "$W10" "$W11" "$W12" "$W13" "$EXPIRES" <<'PY'
import json, pathlib, sys
(impl, vault, auth, bridge, a761, a871, provider, deployer) = sys.argv[1:9]
wiring = sys.argv[9:22]
expires = int(sys.argv[22])
steps = [
    ("authority.setImplementationApproval(implementation, true)", auth, wiring[0]),
    ("authority.setAuthority(761)", auth, wiring[1]),
    ("authority.setAuthority(871)", auth, wiring[2]),
    ("account761.configureDeedRole(authority, Ballet)", a761, wiring[3]),
    ("account871.configureDeedRole(authority, Ballet)", a871, wiring[4]),
    ("vault.setDeedAuthority(authority)", vault, wiring[5]),
    ("vault.lockDeedRights([761,871], purpose, expiresAt)", vault, wiring[6]),
    ("authority.approveDeedByController(deedId, 761)", auth, wiring[7]),
    ("authority.approveDeedByController(deedId, 871)", auth, wiring[8]),
    ("authority.bindLock(1, deedId)", auth, wiring[9]),
    ("authority.setRecorder(bridge)", auth, wiring[10]),
    ("authority.setFacilityCap(315 WETH)", auth, wiring[11]),
    ("bridge.setLifetimeCap(315 WETH)", bridge, wiring[12]),
]
def txhash(name):
    p = pathlib.Path("deploy/live") / (name + ".json")
    return json.loads(p.read_text()).get("transactionHash") if p.exists() else None
creates = {k: json.loads((pathlib.Path("deploy/live") / (k + ".json")).read_text()) for k in ("EWBUnmintedDeedAccount", "EWBUnmintedRightsVault", "EWBMintingRightsAuthority", "EWBAaveDrawdownBridge")}
record = {
    "status": "DEPLOYED_AND_VERIFIED_AWAITING_BALLET_OWNER_WIRING",
    "chainId": 1,
    "financialStatus": "HOLD_ACTIVE",
    "deployer": deployer,
    "owner": "0xc82A59594560A3010F336ebe2e9CC4794DCD46cf",
    "implementation": impl,
    "vault": vault,
    "authority": auth,
    "bridge": bridge,
    "provider": provider,
    "account761": a761,
    "account871": a871,
    "deedLockExpiresAt": expires,
    "etherscan": {
        "implementation": "https://etherscan.io/address/" + impl + "#code",
        "vault": "https://etherscan.io/address/" + vault + "#code",
        "authority": "https://etherscan.io/address/" + auth + "#code",
        "bridge": "https://etherscan.io/address/" + bridge + "#code",
        "bridgeRead": "https://etherscan.io/address/" + bridge + "#readContract",
        "bridgeWrite": "https://etherscan.io/address/" + bridge + "#writeContract",
    },
    "creationTransactions": {k: {"transactionHash": v.get("transactionHash"), "deployedTo": v.get("deployedTo")} for k, v in creates.items()},
    "accountCreationTransactions": {"761": txhash("account761-create"), "871": txhash("account871-create")},
    "owners": {"vault": "Ballet", "authority": "Ballet", "bridge": "Ballet"},
    "remainingOwnerWiring": "deploy/live-wiring-unsigned-txs.json (Ballet signs the 13 owner-only calls in Etherscan)",
    "note": "Deployment and verification do not establish funded borrowing capacity; no borrowing or collateral transfer happens here.",
}
pathlib.Path("deploy/live-deployment.json").write_text(json.dumps(record, indent=2) + "\n")
wiring_payload = {
    "schema": "ewb-live-wiring-unsigned-transactions/v1",
    "status": "UNSIGNED_FOR_BALLET_ETHERSCAN_SIGNING",
    "chainId": 1,
    "signer": "0xc82A59594560A3010F336ebe2e9CC4794DCD46cf",
    "signingMode": "ETHERSCAN_ONLY: Ballet signs these owner-only calls in order; no private key stored here",
    "note": "Nonces follow Ballet's pending nonce at signing; the calls must be sent in order because later calls depend on the earlier state.",
    "transactions": [
        {"step": i + 1, "from": "Ballet", "to": to, "call": call, "data": data}
        for i, (call, to, data) in enumerate(steps)
    ],
}
pathlib.Path("deploy/live-wiring-unsigned-txs.json").write_text(json.dumps(wiring_payload, indent=2) + "\n")
print(json.dumps(record["etherscan"], indent=2))
PY
