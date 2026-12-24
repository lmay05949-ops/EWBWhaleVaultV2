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
read_value() {
  local output_variable=$1 label=$2 target=$3 signature=$4 value
  shift 4
  if value=$(timeout 20s cast call "$target" "$signature" "$@" --block "$block" --rpc-url "$rpc" 2>&1); then
    echo "$label: $value"
    printf -v "$output_variable" '%s' "$value"
  else
    echo "UNAVAILABLE $label: $value"
    failures=$((failures + 1))
    return 1
  fi
}

if ! chain=$(timeout 20s cast chain-id --rpc-url "$rpc" 2>&1) || [[ "$chain" != 1 ]]; then
  echo "UNAVAILABLE: public endpoint did not return Ethereum chain ID 1: $chain"
  exit 1
fi
if ! block=$(timeout 20s cast block-number --rpc-url "$rpc" 2>&1) || [[ ! "$block" =~ ^[0-9]+$ ]]; then
  echo "UNAVAILABLE: latest block number: $block"
  exit 1
fi
# Snapshot a few blocks behind head: load-balanced public nodes may not yet serve the newest block.
if (( block > 12 )); then block=$((block - 12)); fi
echo "Chain ID: $chain; snapshot block: $block"
fetched=0
for attempt in 1 2 3; do
  if block_json=$(timeout 20s cast rpc eth_getBlockByNumber "$(printf '0x%x' "$block")" false --rpc-url "$rpc" 2>&1) &&
    block_hash=$(printf '%s' "$block_json" | python3 -c 'import json,sys; print(json.load(sys.stdin)["hash"])' 2>&1) &&
    block_timestamp=$(printf '%s' "$block_json" | python3 -c 'import json,sys; print(int(json.load(sys.stdin)["timestamp"],0))' 2>&1) &&
    [[ "$block_hash" =~ ^0x[0-9a-fA-F]{64}$ ]]; then
    fetched=1
    break
  fi
  sleep 3
done
if (( fetched )); then
  echo "Snapshot block hash: $block_hash; timestamp: $block_timestamp"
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
if read_value aave_provider "Aave pool addresses provider" "$pool" 'ADDRESSES_PROVIDER()(address)' &&
  valid_address "$aave_provider" &&
  read_value aave_data_provider "Aave pool data provider" "$aave_provider" 'getPoolDataProvider()(address)' &&
  valid_address "$aave_data_provider"; then
  call_at "Aave USDC reserve restrictions (decimals,LTV,liquidationThreshold,bonus,reserveFactor,collateralEnabled,borrowingEnabled,stableBorrowingEnabled,active,frozen)" \
    "$aave_data_provider" 'getReserveConfigurationData(address)(uint256,uint256,uint256,uint256,uint256,bool,bool,bool,bool,bool)' "$usdc"
else
  echo "UNAVAILABLE Aave USDC reserve restrictions: pool data provider missing or invalid."
  failures=$((failures + 1))
fi
if read_value reserve_bitmap "Aave USDC raw reserve configuration bitmap" "$pool" 'getConfiguration(address)(uint256)' "$usdc"; then
  if reserve_flags=$(python3 -c '
import sys
try:
    bitmap = int(sys.argv[1], 0)
except ValueError:
    raise SystemExit(1)
for name, bit in (("active", 56), ("frozen", 57), ("borrowingEnabled", 58),
                  ("stableBorrowingEnabled", 59), ("paused", 60),
                  ("borrowableInIsolation", 61), ("siloedBorrowing", 62),
                  ("flashLoanEnabled", 63)):
    print(f"{name}: {bool((bitmap >> bit) & 1)}")
' "$reserve_bitmap"); then
    echo "Aave USDC decoded reserve flags (snapshot):"
    printf '%s\n' "$reserve_flags"
  else
    echo "UNAVAILABLE: could not decode Aave USDC reserve bitmap."
    failures=$((failures + 1))
  fi
fi
call_at "Aave WETH reserve configuration bitmap" "$pool" 'getConfiguration(address)(uint256)' "$weth"
if read_value beneficiary_data "Beneficiary Aave account data (collateral,debt,availableBorrows,threshold,LTV,healthFactor)" \
  "$pool" 'getUserAccountData(address)(uint256,uint256,uint256,uint256,uint256,uint256)' "$beneficiary"; then
  available_borrows=$(printf '%s\n' "$beneficiary_data" | sed -n '3p')
  echo "Beneficiary available borrowing capacity (Aave base currency units): ${available_borrows:-unavailable}"
fi
call_at "Beneficiary Aave user configuration bitmap" "$pool" 'getUserConfiguration(address)(uint256)' "$beneficiary"
call_at "Beneficiary aWETH balance" "$aweth" 'balanceOf(address)(uint256)' "$beneficiary"
call_at "Beneficiary USDC balance (raw, 6 decimals)" "$usdc" 'balanceOf(address)(uint256)' "$beneficiary"
if valid_address "$delegator"; then
  if read_value delegator_data "Delegator Aave account data (collateral,debt,availableBorrows,threshold,LTV,healthFactor)" \
    "$pool" 'getUserAccountData(address)(uint256,uint256,uint256,uint256,uint256,uint256)' "$delegator"; then
    available_borrows=$(printf '%s\n' "$delegator_data" | sed -n '3p')
    echo "Delegator available borrowing capacity (Aave base currency units): ${available_borrows:-unavailable}"
  fi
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
if valid_address "$adapter"; then
  if configured_contract "Aave drawdown delegatee" "$adapter"; then
    if read_value adapter_owner "Aave delegatee owner" "$adapter" 'owner()(address)' &&
      valid_address "$adapter_owner"; then
      echo "Aave delegatee owner is a nonzero address; authority identity is not independently verified."
    else
      echo "UNAVAILABLE Aave delegatee owner: zero or invalid owner address."
      failures=$((failures + 1))
    fi
    if read_value adapter_recipient "Aave delegatee recipient" "$adapter" 'recipient()(address)'; then
      if [[ "${adapter_recipient,,}" == "${beneficiary,,}" ]]; then
        echo "Aave delegatee recipient matches the configured beneficiary."
      else
        echo "UNAVAILABLE: Aave delegatee recipient does not match the configured beneficiary."
        failures=$((failures + 1))
      fi
    fi
    read_value adapter_cap "Aave delegatee borrowCap (raw USDC units)" "$adapter" 'borrowCap()(uint256)' || true
    read_value adapter_reserve "Aave delegatee repaymentReserve (raw USDC units)" "$adapter" 'repaymentReserve()(uint256)' || true
    read_value adapter_total "Aave delegatee totalOutstanding (raw USDC units)" "$adapter" 'totalOutstanding()(uint256)' || true
    if [[ "${adapter_cap:-}" =~ ^[0-9]+$ && "${adapter_total:-}" =~ ^[0-9]+$ ]] &&
      (( adapter_cap > 0 && adapter_total <= adapter_cap )); then
      echo "Aave delegatee aggregate outstanding does not exceed its configured cap."
    else
      echo "UNAVAILABLE Aave delegatee cap/exposure: invalid values or outstanding exceeds cap."
      failures=$((failures + 1))
    fi
    if valid_address "$delegator"; then
      if read_value adapter_exposure "Aave delegatee delegator-specific outstanding exposure (raw USDC units)" \
        "$adapter" 'outstanding(address)(uint256)' "$delegator" &&
        [[ "${adapter_total:-}" =~ ^[0-9]+$ && "$adapter_exposure" =~ ^[0-9]+$ ]] &&
        (( adapter_exposure <= adapter_total )); then
        echo "Aave delegatee per-delegator exposure is within aggregate exposure."
      else
        echo "UNAVAILABLE Aave delegatee per-delegator exposure exceeds or cannot be reconciled with total."
        failures=$((failures + 1))
      fi
    else
      echo "UNAVAILABLE Aave delegatee per-delegator exposure: EWB_DELEGATOR missing or invalid."
    fi
    if read_value adapter_balance "Aave delegatee USDC balance (raw, 6 decimals)" "$usdc" \
      'balanceOf(address)(uint256)' "$adapter" &&
      [[ "${adapter_reserve:-}" =~ ^[0-9]+$ && "$adapter_balance" =~ ^[0-9]+$ ]] &&
      (( adapter_reserve <= adapter_balance )); then
      echo "Aave repayment reserve is covered by delegatee USDC balance at the diagnostic snapshot."
    else
      echo "UNAVAILABLE Aave repayment reserve coverage: reserve exceeds balance or values invalid."
      failures=$((failures + 1))
    fi
  fi
else
  echo "UNAVAILABLE Aave drawdown delegatee: EWB_DRAW_DOWN_ADAPTER missing or invalid."
  failures=$((failures + 1))
fi

echo "Circle settlement gate: owner-stated values and balances are not Circle authorization or proof of funding."
if configured_contract "Circle settlement gate" "$circle"; then
  for field in 'USDC()(address)' 'settlement()(address)' 'layer()(address)' 'bridge()(address)' 'maxAttestationUsdc()(uint256)' 'attestationCount()(uint256)' 'settledUsdc()(uint256)' 'circleSettled()(bool)'; do
    call_at "Circle $field" "$circle" "$field"
  done
  if read_value circle_usdc "Circle gate configured USDC token" "$circle" 'USDC()(address)' &&
    read_value circle_settlement "Circle settlement address" "$circle" 'settlement()(address)' &&
    valid_address "$circle_usdc" && valid_address "$circle_settlement"; then
    if [[ "${circle_usdc,,}" != "${usdc,,}" ]]; then
      echo "UNAVAILABLE: Circle gate USDC address does not match Ethereum USDC."
      failures=$((failures + 1))
    else
      if read_value circle_decimals "Circle USDC decimals" "$circle_usdc" 'decimals()(uint8)' &&
        [[ "$circle_decimals" == 6 ]]; then
        call_at "Actual USDC balance at Circle settlement (raw, 6 decimals)" \
          "$circle_usdc" 'balanceOf(address)(uint256)' "$circle_settlement"
      else
        echo "UNAVAILABLE: Circle token decimals are not verified as 6."
        failures=$((failures + 1))
      fi
    fi
  else
    echo "UNAVAILABLE Circle settlement token balance: token identity or settlement address missing/invalid."
    failures=$((failures + 1))
  fi
else
  echo "UNAVAILABLE Circle settlement gate: EWB_CIRCLE_SETTLEMENT_GATE missing or invalid."
  failures=$((failures + 1))
fi

echo "EWB CreditBridge: configuration and accounting are not proof of HardScan connectivity or eligibility."
if configured_contract "CreditBridge" "$bridge"; then
  for field in 'owner()(address)' 'vault()(address)' 'oracle()(address)' 'usdc()(address)' 'fundingAddress()(address)' 'paused()(bool)' 'totalPrincipalUsdc()(uint256)' 'totalOutstandingUsdc()(uint256)' 'totalRepaidUsdc()(uint256)' 'totalRecoveredUsdc()(uint256)' 'totalWrittenOffUsdc()(uint256)'; do
    call_at "CreditBridge $field" "$bridge" "$field"
  done
  if read_value bridge_paused "CreditBridge paused state" "$bridge" 'paused()(bool)' &&
    [[ "$bridge_paused" == "false" ]]; then
    echo "CreditBridge is not paused at the diagnostic snapshot."
  else
    echo "UNAVAILABLE: CreditBridge is paused or paused state could not be verified."
    failures=$((failures + 1))
  fi
  if read_value bridge_usdc "CreditBridge configured USDC" "$bridge" 'usdc()(address)' &&
    read_value bridge_funder "CreditBridge funding address" "$bridge" 'fundingAddress()(address)'; then
    if [[ "${bridge_usdc,,}" != "${usdc,,}" ]]; then
      echo "UNAVAILABLE: CreditBridge USDC address does not match Ethereum USDC."
      failures=$((failures + 1))
    elif read_value bridge_decimals "CreditBridge USDC decimals" "$bridge_usdc" 'decimals()(uint8)' &&
      [[ "$bridge_decimals" == 6 ]] && valid_address "$bridge_funder"; then
      call_at "CreditBridge contract USDC balance (raw, 6 decimals)" "$bridge_usdc" 'balanceOf(address)(uint256)' "$bridge"
      call_at "CreditBridge funding address USDC balance (raw, 6 decimals)" "$bridge_usdc" 'balanceOf(address)(uint256)' "$bridge_funder"
      call_at "CreditBridge funding address USDC allowance to bridge (raw, 6 decimals)" "$bridge_usdc" \
        'allowance(address,address)(uint256)' "$bridge_funder" "$bridge"
    else
      echo "UNAVAILABLE CreditBridge funding reads: invalid funding address or USDC decimals."
      failures=$((failures + 1))
    fi
  else
    echo "UNAVAILABLE CreditBridge funding reads: USDC identity or funding address could not be read."
    failures=$((failures + 1))
  fi
  if read_value bridge_oracle "CreditBridge configured oracle" "$bridge" 'oracle()(address)' &&
    valid_address "$bridge_oracle" && configured_contract "CreditBridge oracle" "$bridge_oracle"; then
    if oracle_tier_count=$(timeout 20s cast call "$bridge_oracle" 'TIER_COUNT()(uint8)' --block "$block" --rpc-url "$rpc" 2>/dev/null) &&
      [[ "$oracle_tier_count" =~ ^[0-9]+$ ]] && (( oracle_tier_count > 0 )); then
      echo "CreditBridge oracle tier count: $oracle_tier_count"
      oracle_active=1
      for ((tier=0; tier<oracle_tier_count && tier<4; tier++)); do
        if ! read_value tier_floor "CreditBridge oracle tier $tier floor" "$bridge_oracle" \
          'getTierFloorETH(uint8)(uint256)' "$tier" || [[ ! "$tier_floor" =~ ^[0-9]+$ ]] || (( tier_floor == 0 )); then
          oracle_active=0
        fi
      done
      if read_value oracle_price "CreditBridge oracle ETH/USD price" "$bridge_oracle" 'getETHUSDPrice()(uint256)' &&
        [[ "$oracle_price" =~ ^[0-9]+$ ]] && (( oracle_price > 0 && oracle_active == 1 )); then
        echo "CreditBridge tiered oracle is responsive with positive snapshot price and floors; per-lock tier eligibility remains unverified."
      else
        echo "DIAGNOSTIC: tiered oracle selector absent; checking legacy oracle interface."
        echo "UNAVAILABLE CreditBridge tiered oracle: positive price or all configured tier floors not verified."
        failures=$((failures + 1))
      fi
    else
      if read_value legacy_floor "CreditBridge legacy oracle floor" "$bridge_oracle" 'getFloorPriceETH()(uint256)' &&
        read_value oracle_price "CreditBridge oracle ETH/USD price" "$bridge_oracle" 'getETHUSDPrice()(uint256)' &&
        read_value manual_floor "CreditBridge manual-floor mode" "$bridge_oracle" 'useManualFloor()(bool)'; then
        legacy_fresh=true
        if [[ "$manual_floor" == "true" ]]; then
          if read_value manual_set_at "CreditBridge manual-floor set time" "$bridge_oracle" 'manualFloorSetAt()(uint256)' &&
            read_value manual_max_age "CreditBridge manual-floor max age" "$bridge_oracle" 'manualFloorMaxAge()(uint256)' &&
            [[ "$manual_set_at" =~ ^[0-9]+$ && "$manual_max_age" =~ ^[0-9]+$ ]] &&
            (( manual_set_at > 0 && manual_max_age > 0 && block_timestamp >= manual_set_at &&
              block_timestamp - manual_set_at <= manual_max_age )); then
            echo "CreditBridge manual oracle floor is fresh at the snapshot timestamp."
          else
            legacy_fresh=false
            echo "UNAVAILABLE CreditBridge manual oracle floor is stale or invalid."
          fi
        fi
        if [[ "$legacy_floor" =~ ^[0-9]+$ && "$oracle_price" =~ ^[0-9]+$ ]] &&
          (( legacy_floor > 0 && oracle_price > 0 )) && [[ "$legacy_fresh" == true ]]; then
          echo "CreditBridge legacy oracle responds with positive floor and ETH/USD price."
        else
          echo "UNAVAILABLE CreditBridge legacy oracle is inactive or invalid."
          failures=$((failures + 1))
        fi
      else
        echo "UNAVAILABLE CreditBridge oracle: neither tiered nor legacy read set validated."
        failures=$((failures + 1))
      fi
    fi
  else
    echo "UNAVAILABLE CreditBridge oracle: missing, invalid or no deployed runtime."
    failures=$((failures + 1))
  fi
else
  echo "UNAVAILABLE CreditBridge: EWB_CREDIT_BRIDGE missing or invalid."
  failures=$((failures + 1))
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
else
  echo "UNAVAILABLE Revolving facility: EWB_REVOLVING_FACILITY missing or invalid."
  failures=$((failures + 1))
fi

if final_block_json=$(timeout 20s cast rpc eth_getBlockByNumber "$(printf '0x%x' "$block")" false --rpc-url "$rpc" 2>&1) &&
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
