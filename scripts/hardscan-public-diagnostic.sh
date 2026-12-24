#!/usr/bin/env bash
set -uo pipefail

echo "DIAGNOSTIC ONLY: public RPC results cannot authorize release. Financial HOLD remains."
echo "Target facility: 1000000 USDC; initial draw: 160000 USDC; security scope: HardScan only."
echo "UTC: $(date -u +%FT%TZ); revision: ${GITHUB_SHA:-unknown}; run: ${GITHUB_RUN_ID:-local}"

rpc=${PUBLIC_RPC_URL:-}
if [[ "$rpc" != https://ethereum-rpc.publicnode.com ]]; then
  echo "ERROR: expected the designated public diagnostic endpoint."
  exit 1
fi

failures=0
read_rpc() {
  local label=$1 output
  shift
  if output=$(timeout 20s cast "$@" --rpc-url "$rpc" 2>&1); then
    printf '%s: %s\n' "$label" "$output"
  else
    printf 'UNAVAILABLE %s: %s\n' "$label" "$output"
    failures=$((failures + 1))
  fi
}
valid_address() {
  [[ "$1" =~ ^0x[0-9a-fA-F]{40}$ && "${1,,}" != 0x0000000000000000000000000000000000000000 ]]
}
configured_contract() {
  local name=$1 address=$2 code
  if ! valid_address "$address"; then
    echo "UNAVAILABLE $name: address missing or invalid."
    failures=$((failures + 1))
    return 1
  fi
  if ! code=$(timeout 20s cast code "$address" --block "$block" --rpc-url "$rpc" 2>&1); then
    echo "UNAVAILABLE $name runtime: $code"
    failures=$((failures + 1))
    return 1
  fi
  if [[ ! "$code" =~ ^0x([0-9a-fA-F]{2})+$ ]]; then
    echo "UNAVAILABLE $name: no valid contract runtime at $address."
    failures=$((failures + 1))
    return 1
  fi
  echo "$name contract: $address"
}
call_at() {
  local label=$1 target=$2 signature=$3
  shift 3
  read_rpc "$label" call "$target" "$signature" "$@" --block "$block"
}

if ! chain=$(timeout 20s cast chain-id --rpc-url "$rpc" 2>&1) || [[ "$chain" != 1 ]]; then
  echo "UNAVAILABLE: public endpoint did not return Ethereum chain ID 1: $chain"
  exit 1
fi
if ! block=$(timeout 20s cast block-number --rpc-url "$rpc" 2>&1) || [[ ! "$block" =~ ^[0-9]+$ ]]; then
  echo "UNAVAILABLE: latest block number: $block"
  exit 1
fi
echo "Chain ID: $chain; snapshot block: $block"
if block_json=$(timeout 20s cast block "$block" --json --rpc-url "$rpc" 2>&1) &&
  block_hash=$(printf '%s' "$block_json" | python3 -c 'import json,sys; print(json.load(sys.stdin)["hash"])' 2>&1) &&
  [[ "$block_hash" =~ ^0x[0-9a-fA-F]{64}$ ]]; then
  echo "Snapshot block hash: $block_hash"
else
  echo "UNAVAILABLE snapshot block hash: ${block_hash:-$block_json}"
  exit 1
fi

echo "Anchor runtime and proxy resolution; public RPC is not authenticated."
if ! timeout 180s bash scripts/hardscan-public-anchor-probe.sh "$block" "$block_hash"; then
  echo "UNAVAILABLE: anchor runtime or proxy probe incomplete."
  failures=$((failures + 1))
fi
anchor=0x41c8b00093855785d3fb7C1dc1A4c8e5228e4fe9
read_rpc "Anchor runtime at historical block 26685509" code "$anchor" --block 26685509
read_rpc "Anchor runtime at snapshot block $block" code "$anchor" --block "$block"

pool=0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2
usdc=0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48
weth=0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2
aweth=0x4d5F47FA6A74757f35C14fD3a6Ef8E3C9BC514E8
beneficiary=0xc82A59594560A3010F336ebe2e9CC4794DCD46cf
delegator=${EWB_DELEGATOR:-}
adapter=${EWB_DRAW_DOWN_ADAPTER:-}
circle=${EWB_CIRCLE_SETTLEMENT_GATE:-}
bridge=${EWB_CREDIT_BRIDGE:-}
facility=${EWB_REVOLVING_FACILITY:-}

resolve_debt_token() {
  local provider current_pool data_provider tokens token_code underlying
  local -a token_addresses
  if ! provider=$(timeout 20s cast call "$pool" 'ADDRESSES_PROVIDER()(address)' --block "$block" --rpc-url "$rpc" 2>&1) || ! valid_address "$provider"; then
    echo "UNAVAILABLE Aave addresses provider: $provider" >&2
    return 1
  fi
  if ! current_pool=$(timeout 20s cast call "$provider" 'getPool()(address)' --block "$block" --rpc-url "$rpc" 2>&1) || [[ "${current_pool,,}" != "${pool,,}" ]]; then
    echo "UNAVAILABLE Aave pool configuration mismatch: $current_pool" >&2
    return 1
  fi
  if ! data_provider=$(timeout 20s cast call "$provider" 'getPoolDataProvider()(address)' --block "$block" --rpc-url "$rpc" 2>&1) || ! valid_address "$data_provider"; then
    echo "UNAVAILABLE Aave data provider: $data_provider" >&2
    return 1
  fi
  if ! tokens=$(timeout 20s cast call "$data_provider" 'getReserveTokensAddresses(address)(address,address,address)' "$usdc" --block "$block" --rpc-url "$rpc" 2>&1); then
    echo "UNAVAILABLE Aave USDC reserve tokens: $tokens" >&2
    return 1
  fi
  mapfile -t token_addresses <<< "$tokens"
  if [[ ${#token_addresses[@]} != 3 ]] || ! valid_address "${token_addresses[2]}"; then
    echo "UNAVAILABLE Aave USDC variable debt token: invalid reserve configuration" >&2
    return 1
  fi
  if ! token_code=$(timeout 20s cast code "${token_addresses[2]}" --block "$block" --rpc-url "$rpc" 2>&1) || [[ ! "$token_code" =~ ^0x([0-9a-fA-F]{2})+$ ]]; then
    echo "UNAVAILABLE Aave USDC variable debt token runtime: $token_code" >&2
    return 1
  fi
  if ! underlying=$(timeout 20s cast call "${token_addresses[2]}" 'UNDERLYING_ASSET_ADDRESS()(address)' --block "$block" --rpc-url "$rpc" 2>&1) || [[ "${underlying,,}" != "${usdc,,}" ]]; then
    echo "UNAVAILABLE Aave variable debt underlying mismatch: $underlying" >&2
    return 1
  fi
  printf '%s\n' "${token_addresses[2]}"
}

echo "Aave V3: configuration is a raw bitmap; existing WETH positions are diagnostic only and are not HardScan security."
if debt=$(resolve_debt_token); then
  echo "Aave USDC variable debt token from snapshot reserve configuration: $debt"
else
  echo "UNAVAILABLE Aave USDC variable debt token; debt and delegation reads skipped."
  failures=$((failures + 1))
  debt=
fi
call_at "USDC reserve configuration bitmap" "$pool" 'getConfiguration(address)(uint256)' "$usdc"
call_at "WETH reserve configuration bitmap" "$pool" 'getConfiguration(address)(uint256)' "$weth"
call_at "Beneficiary Aave account data" "$pool" 'getUserAccountData(address)(uint256,uint256,uint256,uint256,uint256,uint256)' "$beneficiary"
call_at "Beneficiary Aave user configuration bitmap" "$pool" 'getUserConfiguration(address)(uint256)' "$beneficiary"
call_at "Beneficiary aWETH balance" "$aweth" 'balanceOf(address)(uint256)' "$beneficiary"
call_at "Beneficiary USDC balance (raw, 6 decimals)" "$usdc" 'balanceOf(address)(uint256)' "$beneficiary"
if valid_address "$delegator"; then
  call_at "Delegator Aave account data" "$pool" 'getUserAccountData(address)(uint256,uint256,uint256,uint256,uint256,uint256)' "$delegator"
  call_at "Delegator Aave user configuration bitmap" "$pool" 'getUserConfiguration(address)(uint256)' "$delegator"
  call_at "Delegator aWETH balance" "$aweth" 'balanceOf(address)(uint256)' "$delegator"
  if valid_address "$debt"; then
    call_at "Delegator USDC variable debt" "$debt" 'balanceOf(address)(uint256)' "$delegator"
  fi
else
  echo "UNAVAILABLE Aave delegator: address missing or invalid."
  failures=$((failures + 1))
fi
if valid_address "$delegator" && valid_address "$adapter" && valid_address "$debt"; then
  call_at "USDC credit delegation allowance" "$debt" 'borrowAllowance(address,address)(uint256)' "$delegator" "$adapter"
else
  echo "UNAVAILABLE Aave credit delegation: delegator, adapter or verified debt token missing or invalid."
  failures=$((failures + 1))
fi

echo "Circle settlement gate: owner-stated values and balances are not Circle authorization or proof of funding."
if configured_contract "Circle settlement gate" "$circle"; then
  for field in 'settlement()(address)' 'layer()(address)' 'bridge()(address)' 'maxAttestationUsdc()(uint256)' 'attestationCount()(uint256)' 'settledUsdc()(uint256)' 'circleSettled()(bool)'; do
    call_at "Circle $field" "$circle" "$field"
  done
fi

echo "EWB CreditBridge: configuration and accounting are not proof of HardScan connectivity or eligibility."
if configured_contract "CreditBridge" "$bridge"; then
  for field in 'owner()(address)' 'vault()(address)' 'oracle()(address)' 'usdc()(address)' 'fundingAddress()(address)' 'paused()(bool)' 'totalPrincipalUsdc()(uint256)' 'totalOutstandingUsdc()(uint256)' 'totalRepaidUsdc()(uint256)' 'totalRecoveredUsdc()(uint256)' 'totalWrittenOffUsdc()(uint256)'; do
    call_at "CreditBridge $field" "$bridge" "$field"
  done
  call_at "CreditBridge USDC balance" "$usdc" 'balanceOf(address)(uint256)' "$bridge"
  if bridge_funder=$(timeout 20s cast call "$bridge" 'fundingAddress()(address)' --block "$block" --rpc-url "$rpc" 2>&1) && valid_address "$bridge_funder"; then
    call_at "CreditBridge funder USDC balance" "$usdc" 'balanceOf(address)(uint256)' "$bridge_funder"
    call_at "CreditBridge funder USDC allowance" "$usdc" 'allowance(address,address)(uint256)' "$bridge_funder" "$bridge"
  else
    echo "UNAVAILABLE CreditBridge funding balance and allowance: funding address read failed or invalid: $bridge_funder"
    failures=$((failures + 1))
  fi
fi

echo "Revolving facility: on-chain prototype values are not independent lender approval."
if configured_contract "Revolving facility" "$facility"; then
  for field in 'funder()(address)' 'approvedLimit()(uint256)' 'outstanding()(uint256)' 'available()(uint256)'; do
    call_at "Facility $field" "$facility" "$field"
  done
  if funder=$(timeout 20s cast call "$facility" 'funder()(address)' --block "$block" --rpc-url "$rpc" 2>&1) && valid_address "$funder"; then
    call_at "Facility funder USDC balance" "$usdc" 'balanceOf(address)(uint256)' "$funder"
    call_at "Facility funder USDC allowance" "$usdc" 'allowance(address,address)(uint256)' "$funder" "$facility"
  else
    echo "UNAVAILABLE facility funding balance and allowance: funder read failed or invalid: $funder"
    failures=$((failures + 1))
  fi
fi

if final_block_json=$(timeout 20s cast block "$block" --json --rpc-url "$rpc" 2>&1) &&
  final_hash=$(printf '%s' "$final_block_json" | python3 -c 'import json,sys; print(json.load(sys.stdin)["hash"])' 2>&1) &&
  [[ "${final_hash,,}" == "${block_hash,,}" ]]; then
  echo "Snapshot block hash unchanged: $final_hash"
else
  echo "UNAVAILABLE: snapshot block hash could not be revalidated or changed."
  failures=$((failures + 1))
fi
echo "Combined facility accounting: UNVERIFIED; do not sum overlapping balances or treat these reads as authorized liquidity."
echo "Authenticated execution, independent underwriting and funding evidence remain required. HOLD remains."
if (( failures > 0 )); then
  echo "Diagnostic incomplete: $failures missing or failed reads."
  exit 1
fi
