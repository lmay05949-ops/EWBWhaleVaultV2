#!/usr/bin/env bash
# Read-only go-live preflight for the three-right EWB flow.
#
# No wallet, no private key, no transaction: only eth_chainId, eth_blockNumber,
# eth_getCode, eth_call and eth_getBalance at ONE pinned Mainnet block. Any read
# that reverts or fails prints "Unavailable" (never 0). An address that is not
# supplied, or has no code at the pinned block, prints "NOT DEPLOYED".
#
# Exit code: 0 when every supplied check passes (undeployed items are INFO,
# not failures), 1 when a supplied address fails a check.

set -uo pipefail

RPC_URL="${RPC_URL:-https://ethereum-rpc.publicnode.com}"

OWNER="0xc82A59594560A3010F336ebe2e9CC4794DCD46cf"
COLLECTION="0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4"
REGISTRY="0x000000006551c19487814612e58FE06813775758"
WETH="0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2"
USDC="0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48"
ORACLE="${ORACLE_ADDRESS:-0x5a82a37899219f58cBd21D7F1873554eb5A21bEe}"
VAULT_ADDRESS="${VAULT_ADDRESS:-}"
BRIDGE_ADDRESS="${BRIDGE_ADDRESS:-}"
FUNDING_ADDRESS="${FUNDING_ADDRESS:-}"
BORROWER_ADDRESS="${BORROWER_ADDRESS:-}"
EXPECT_LTV_BPS="${EXPECT_LTV_BPS:-}"
EXPECT_MAX_PER_LOCK_USDC="${EXPECT_MAX_PER_LOCK_USDC:-}"
EXPECT_TERM_SECONDS="${EXPECT_TERM_SECONDS:-}"
EXPECT_MAX_DEVIATION_BPS="${EXPECT_MAX_DEVIATION_BPS:-}"
CHECK_TOKEN_IDS="${CHECK_TOKEN_IDS:-}"
VAULT_LOCK_TERM=""

OLD_VAULT="0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529"
OLD_BRIDGE="0xb4145e014A8338531f136FE73ECFed0dd452BA57"
# Recorded predicted account implementation (dry-run reading); the lifecycle
# vault takes it as its constructor argument. Override if the nonce changed.
ACCOUNT_IMPLEMENTATION="${ACCOUNT_IMPLEMENTATION_ADDRESS:-0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC}"

FAILS=0

pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; FAILS=$((FAILS + 1)); }
info() { echo "INFO  $*"; }

read_call() {
    local to="$1"
    shift
    local out
    if ! out=$(cast call "$to" "$@" --rpc-url "$RPC_URL" --block "$BLOCK" 2>/dev/null); then
        echo "Unavailable"
        return 0
    fi
    echo "$out"
}

clean() {
    # Drop cast's trailing annotation (" [1.5e21]") and any quotes.
    local v="${1%% *}"
    echo "${v//\"/}"
}

word_to_addr() {
    local v
    v=$(clean "$1")
    if [[ "$v" == 0x* ]]; then
        if [[ ${#v} -gt 42 ]]; then
            echo "0x${v: -40}" | tr 'A-Z' 'a-z'
        else
            echo "$v" | tr 'A-Z' 'a-z'
        fi
    else
        echo "$v" | tr 'A-Z' 'a-z'
    fi
}

word_to_dec() {
    local v
    v=$(clean "$1")
    case "$v" in
        0x*) cast to-dec "$v" 2>/dev/null || echo "Unavailable" ;;
        true) echo "1" ;;
        false) echo "0" ;;
        *) echo "$v" ;;
    esac
}

code_len() {
    local code
    if ! code=$(cast code "$1" --rpc-url "$RPC_URL" --block "$BLOCK" 2>/dev/null); then
        echo "-1"
        return 0
    fi
    if [[ "$code" == "0x" ]]; then
        echo "0"
        return 0
    fi
    echo $(((${#code} - 2) / 2))
}

check_addr() { # label actual expected
    local actual
    actual=$(word_to_addr "$2")
    if [[ "$actual" == "$(echo "$3" | tr 'A-Z' 'a-z')" ]]; then
        pass "$1 = $3"
    else
        fail "$1 = $2 (expected $3)"
    fi
}

check_dec() { # label raw expected
    local actual
    actual=$(word_to_dec "$2")
    if [[ "$actual" == "$3" ]]; then
        pass "$1 = $3"
    else
        fail "$1 = $actual (expected $3)"
    fi
}

check_equal() { # label actual expected
    if [[ "$2" == "$3" ]]; then
        pass "$1 = $3"
    else
        fail "$1 = $2 (expected $3)"
    fi
}

echo "== EWB go-live preflight (read-only) =="
echo "rpc: $RPC_URL"

CHAIN_ID=$(cast chain-id --rpc-url "$RPC_URL" 2>/dev/null || echo "Unavailable")
if [[ "$CHAIN_ID" == "1" ]]; then
    pass "chain id = 1"
else
    fail "chain id = $CHAIN_ID (expected 1)"
fi

LATEST=$(cast block-number --rpc-url "$RPC_URL" 2>/dev/null || echo "0")
if [[ "$LATEST" =~ ^[0-9]+$ && "$LATEST" -gt 100 ]]; then
    BLOCK=$((LATEST - 10))
else
    echo "FAIL  could not read the block number"
    exit 1
fi
TIMESTAMP=$(cast block "$BLOCK" --field timestamp --rpc-url "$RPC_URL" 2>/dev/null || echo "Unavailable")
echo "pinned block: $BLOCK"
echo "pinned timestamp: $TIMESTAMP"
echo ""

echo "-- Fixed Mainnet contracts --"
for pair in "registry:$REGISTRY" "collection:$COLLECTION" "WETH:$WETH" "USDC:$USDC" "oracle:$ORACLE"; do
    name="${pair%%:*}"
    addr="${pair#*:}"
    len=$(code_len "$addr")
    if [[ "$len" -gt 0 ]]; then
        pass "$name $addr has code ($len bytes)"
    else
        fail "$name $addr has no code at block $BLOCK"
    fi
done

check_dec "USDC.decimals()" "$(read_call "$USDC" 'decimals()(uint8)')" "6"
SYMBOL=$(read_call "$WETH" 'symbol()(string)')
info "WETH.symbol() = $SYMBOL"

echo ""
echo "-- Collection 0x0c06...e3A4 --"
info "owner() = $(word_to_addr "$(read_call "$COLLECTION" 'owner()(address)')")"
info "paused() = $(word_to_dec "$(read_call "$COLLECTION" 'paused()(bool)')")"
info "totalSupply() = $(word_to_dec "$(read_call "$COLLECTION" 'totalSupply()(uint256)')")"
info "tokenPoolCount() = $(word_to_dec "$(read_call "$COLLECTION" 'tokenPoolCount()(uint256)')")"

echo ""
echo "-- Candidate token IDs CHECK_TOKEN_IDS --"
if [[ -z "$CHECK_TOKEN_IDS" ]]; then
    info "no candidate token IDs supplied"
else
    OWNER_LC=$(echo "$OWNER" | tr 'A-Z' 'a-z')
    for tid in $CHECK_TOKEN_IDS; do
        if [[ ! "$tid" =~ ^[0-9]+$ ]]; then
            continue
        fi
        OWNER_WORD=$(read_call "$COLLECTION" 'ownerOf(uint256)(address)' "$tid")
        if [[ "$OWNER_WORD" == "Unavailable" ]]; then
            info "token $tid ownerOf = Unavailable (unminted or read failed)"
        else
            OWNER_ADDR=$(word_to_addr "$OWNER_WORD")
            TAG=""
            if [[ "$tid" == "636" || "$tid" == "640" ]]; then
                TAG=" EXCLUDED"
            fi
            if [[ "$OWNER_ADDR" == "$OWNER_LC" ]]; then
                pass "token $tid ownerOf = $OWNER_ADDR (administrator wallet)$TAG"
            else
                info "token $tid ownerOf = $OWNER_ADDR (not the administrator)$TAG"
            fi
        fi
        info "token $tid tokenURI = $(clean "$(read_call "$COLLECTION" 'tokenURI(uint256)(string)' "$tid")")"
    done
fi

echo ""
echo "-- Oracle --"
ORACLE_ETH_USD=$(read_call "$ORACLE" 'getETHUSDPrice()(uint256)')
info "oracle $ORACLE getETHUSDPrice() = $(word_to_dec "$ORACLE_ETH_USD")"
info "oracle getFloorPriceETH() = $(word_to_dec "$(read_call "$ORACLE" 'getFloorPriceETH()(uint256)')")"
info "oracle manualFloorETH() = $(word_to_dec "$(read_call "$ORACLE" 'manualFloorETH()(uint256)')")"
info "oracle manualFloorSetAt() = $(word_to_dec "$(read_call "$ORACLE" 'manualFloorSetAt()(uint256)')")"
info "oracle manualFloorMaxAge() = $(word_to_dec "$(read_call "$ORACLE" 'manualFloorMaxAge()(uint256)')")"
info "oracle chainlinkMaxAge() = $(word_to_dec "$(read_call "$ORACLE" 'chainlinkMaxAge()(uint256)')")"
info "oracle maxManualFloorNoTwap() = $(word_to_dec "$(read_call "$ORACLE" 'maxManualFloorNoTwap()(uint256)')")"
for tier in 0 1 2 3; do
    info "oracle getTierFloorETH($tier) = $(word_to_dec "$(read_call "$ORACLE" 'getTierFloorETH(uint8)(uint256)' "$tier")")"
done
info "oracle owner() = $(word_to_addr "$(read_call "$ORACLE" 'owner()(address)')")"
FEED=$(word_to_addr "$(read_call "$ORACLE" 'ETH_USD_FEED()(address)')")
info "oracle ETH_USD_FEED() = $FEED"
if [[ "$FEED" == 0x* && ${#FEED} -eq 42 ]]; then
    info "feed.decimals() = $(word_to_dec "$(read_call "$FEED" 'decimals()(uint8)')")"
    info "feed.description() = $(read_call "$FEED" 'description()(string)')"
fi

echo ""
echo "-- Existing verified route (context only, not the fresh vault) --"
info "0x7048...7529 owner() = $(word_to_addr "$(read_call "$OLD_VAULT" 'owner()(address)')")"
info "0x7048...7529 tiersLocked() = $(word_to_dec "$(read_call "$OLD_VAULT" 'tiersLocked()(bool)')")"
info "0x7048...7529 lockCount() = $(word_to_dec "$(read_call "$OLD_VAULT" 'lockCount()(uint256)')")"
info "0x7048...7529 creditBridge() = $(word_to_addr "$(read_call "$OLD_VAULT" 'creditBridge()(address)')")"
info "0xb414...BA57 whaleVault() = $(word_to_addr "$(read_call "$OLD_BRIDGE" 'whaleVault()(address)')")"

echo ""
echo "-- Fresh vault VAULT_ADDRESS --"
if [[ -z "$VAULT_ADDRESS" ]]; then
    info "fresh vault: NOT DEPLOYED (no VAULT_ADDRESS supplied)"
else
    VAULT_LEN=$(code_len "$VAULT_ADDRESS")
    if [[ "$VAULT_LEN" -le 0 ]]; then
        info "fresh vault $VAULT_ADDRESS: NOT DEPLOYED (no code at block $BLOCK)"
    else
        pass "fresh vault $VAULT_ADDRESS has code ($VAULT_LEN bytes)"
        check_addr "vault.owner()" "$(read_call "$VAULT_ADDRESS" 'owner()(address)')" "$OWNER"
        check_addr "vault.oracle()" "$(read_call "$VAULT_ADDRESS" 'oracle()(address)')" "$ORACLE"
        check_dec "vault.tiersLocked()" "$(read_call "$VAULT_ADDRESS" 'tiersLocked()(bool)')" "0"
        info "vault.paused() = $(word_to_dec "$(read_call "$VAULT_ADDRESS" 'paused()(bool)')")"
        info "vault.lockCount() = $(word_to_dec "$(read_call "$VAULT_ADDRESS" 'lockCount()(uint256)')")"
        info "vault.totalLockedFaceETH() = $(word_to_dec "$(read_call "$VAULT_ADDRESS" 'totalLockedFaceETH()(uint256)')")"
        info "vault.TOTAL_CREDIT_ETH() = $(word_to_dec "$(read_call "$VAULT_ADDRESS" 'TOTAL_CREDIT_ETH()(uint256)')")"
        info "vault.MAX_LOCK_FACE_ETH() = $(word_to_dec "$(read_call "$VAULT_ADDRESS" 'MAX_LOCK_FACE_ETH()(uint256)')")"
        info "vault.SNAPSHOT_MAX_DEV_BPS() = $(word_to_dec "$(read_call "$VAULT_ADDRESS" 'SNAPSHOT_MAX_DEV_BPS()(uint256)')")"
        info "vault.MAX_LOCK_TERM() = $(word_to_dec "$(read_call "$VAULT_ADDRESS" 'MAX_LOCK_TERM()(uint256)')")"
        VAULT_LOCK_TERM=$(word_to_dec "$(read_call "$VAULT_ADDRESS" 'LOCK_TERM()(uint256)')")
        info "vault.LOCK_TERM() = $VAULT_LOCK_TERM"
        if [[ "$VAULT_LOCK_TERM" != "Unavailable" && -n "$VAULT_LOCK_TERM" ]]; then
            check_equal "vault.LOCK_TERM() is the agreed 730 days" "$VAULT_LOCK_TERM" "63072000"
        fi
        info "vault.guardian() = $(word_to_addr "$(read_call "$VAULT_ADDRESS" 'guardian()(address)')")"
        info "vault accountImplementation() = $(word_to_addr "$(read_call "$VAULT_ADDRESS" 'accountImplementation()(address)')")"
        info "vault EXCLUDED_TOKEN_ID_A() = $(word_to_dec "$(read_call "$VAULT_ADDRESS" 'EXCLUDED_TOKEN_ID_A()(uint256)')")"
        info "vault EXCLUDED_TOKEN_ID_B() = $(word_to_dec "$(read_call "$VAULT_ADDRESS" 'EXCLUDED_TOKEN_ID_B()(uint256)')")"
        VAULT_BRIDGE=$(read_call "$VAULT_ADDRESS" 'creditBridge()(address)')
        if [[ -n "$BRIDGE_ADDRESS" ]]; then
            check_addr "vault.creditBridge()" "$VAULT_BRIDGE" "$BRIDGE_ADDRESS"
        else
            info "vault.creditBridge() = $(word_to_addr "$VAULT_BRIDGE")"
        fi
    fi
fi

echo ""
echo "-- Credit bridge BRIDGE_ADDRESS --"
if [[ -z "$BRIDGE_ADDRESS" ]]; then
    info "credit bridge: NOT DEPLOYED (no BRIDGE_ADDRESS supplied)"
else
    BRIDGE_LEN=$(code_len "$BRIDGE_ADDRESS")
    if [[ "$BRIDGE_LEN" -le 0 ]]; then
        info "credit bridge $BRIDGE_ADDRESS: NOT DEPLOYED (no code at block $BLOCK)"
    else
        pass "credit bridge $BRIDGE_ADDRESS has code ($BRIDGE_LEN bytes)"
        BRIDGE_WHALE=$(read_call "$BRIDGE_ADDRESS" 'whaleVault()(address)')
        if [[ -n "$VAULT_ADDRESS" ]]; then
            check_addr "bridge.whaleVault() back-pointer" "$BRIDGE_WHALE" "$VAULT_ADDRESS"
        else
            info "bridge.whaleVault() = $(word_to_addr "$BRIDGE_WHALE")"
        fi
        check_addr "bridge.oracle()" "$(read_call "$BRIDGE_ADDRESS" 'oracle()(address)')" "$ORACLE"
        check_addr "bridge.usdc()" "$(read_call "$BRIDGE_ADDRESS" 'usdc()(address)')" "$USDC"
        info "bridge.fundingAddress() = $(word_to_addr "$(read_call "$BRIDGE_ADDRESS" 'fundingAddress()(address)')")"
        BRIDGE_LTV=$(word_to_dec "$(read_call "$BRIDGE_ADDRESS" 'ltvBps()(uint256)')")
        BRIDGE_CAP=$(word_to_dec "$(read_call "$BRIDGE_ADDRESS" 'maxPerLockUsdc()(uint256)')")
        BRIDGE_TERM=$(word_to_dec "$(read_call "$BRIDGE_ADDRESS" 'termSeconds()(uint256)')")
        BRIDGE_DEV=$(word_to_dec "$(read_call "$BRIDGE_ADDRESS" 'maxDeviationBps()(uint256)')")
        info "bridge.ltvBps() = $BRIDGE_LTV"
        info "bridge.maxPerLockUsdc() = $BRIDGE_CAP"
        info "bridge.termSeconds() = $BRIDGE_TERM"
        info "bridge.maxDeviationBps() = $BRIDGE_DEV"
        if [[ -n "$EXPECT_LTV_BPS" ]]; then
            check_equal "bridge.ltvBps() matches approved value" "$BRIDGE_LTV" "$EXPECT_LTV_BPS"
        fi
        if [[ -n "$EXPECT_MAX_PER_LOCK_USDC" ]]; then
            check_equal "bridge.maxPerLockUsdc() matches approved value" "$BRIDGE_CAP" "$EXPECT_MAX_PER_LOCK_USDC"
        fi
        if [[ -n "$EXPECT_TERM_SECONDS" ]]; then
            check_equal "bridge.termSeconds() matches approved value" "$BRIDGE_TERM" "$EXPECT_TERM_SECONDS"
        fi
        if [[ -n "$VAULT_ADDRESS" && -n "$VAULT_LOCK_TERM" && "$VAULT_LOCK_TERM" != "Unavailable" ]]; then
            check_equal "bridge.termSeconds() equals vault.LOCK_TERM()" "$BRIDGE_TERM" "$VAULT_LOCK_TERM"
        fi
        if [[ -n "$EXPECT_MAX_DEVIATION_BPS" ]]; then
            check_equal "bridge.maxDeviationBps() matches approved value" "$BRIDGE_DEV" "$EXPECT_MAX_DEVIATION_BPS"
        fi
        info "bridge.paused() = $(word_to_dec "$(read_call "$BRIDGE_ADDRESS" 'paused()(bool)')")"
        info "bridge.owner() = $(word_to_addr "$(read_call "$BRIDGE_ADDRESS" 'owner()(address)')")"
    fi
fi

echo ""
echo "-- USDC funding address FUNDING_ADDRESS --"
if [[ -z "$FUNDING_ADDRESS" ]]; then
    info "funding address: not supplied"
else
    info "USDC.balanceOf(funding) = $(word_to_dec "$(read_call "$USDC" 'balanceOf(address)(uint256)' "$FUNDING_ADDRESS")")"
    if [[ -n "$BRIDGE_ADDRESS" ]]; then
        info "USDC.allowance(funding, bridge) = $(word_to_dec "$(read_call "$USDC" 'allowance(address,address)(uint256)' "$FUNDING_ADDRESS" "$BRIDGE_ADDRESS")")"
    else
        info "USDC.allowance(funding, bridge) = Unavailable (no BRIDGE_ADDRESS supplied)"
    fi
fi

echo ""
echo "-- Deployment package (read-only: creation bytecode hashes and gas estimate) --"
DEPLOYER="${DEPLOYER_ADDRESS:-0xc82A59594560A3010F336ebe2e9CC4794DCD46cf}"
for entry in "EWBTokenBoundAccount:contracts/EWBTokenBoundAccount.sol" "EWBFloorOracleFresh:contracts/EWBFloorOracleFresh.sol" "EWBWhaleVaultLifecycle:contracts/EWBWhaleVaultLifecycle.sol" "EWBCreditBridge:contracts/EWBCreditBridge.sol" "EWBWhaleVaultFresh:contracts/EWBWhaleVaultFresh.sol" "EWBBackingVerifier:contracts/EWBBackingVerifier.sol"; do
    name="${entry%%:*}"
    file="${entry#*:}"
    if code=$(forge inspect "$file:$name" bytecode 2>/dev/null); then
        if [[ -n "$code" && "$code" != "0x" ]]; then
            hash=$(printf '%s' "$code" | sha256sum | awk '{print $1}')
            bytes=$(((${#code} - 2) / 2))
            info "$name creation bytecode sha256=$hash size=$bytes"
        else
            fail "$name creation bytecode is empty"
        fi
    else
        fail "$name creation bytecode unavailable"
    fi
done

TOKEN_CODE=$(forge inspect "contracts/EWBTokenBoundAccount.sol:EWBTokenBoundAccount" bytecode 2>/dev/null || echo "")
ORACLE_CODE=$(forge inspect "contracts/EWBFloorOracleFresh.sol:EWBFloorOracleFresh" bytecode 2>/dev/null || echo "")
VAULT_CODE=$(forge inspect "contracts/EWBWhaleVaultLifecycle.sol:EWBWhaleVaultLifecycle" bytecode 2>/dev/null || echo "")
BRIDGE_CODE=$(forge inspect "contracts/EWBCreditBridge.sol:EWBCreditBridge" bytecode 2>/dev/null || echo "")

ORACLE_ENC=""
if [[ "$FEED" == 0x* && ${#FEED} -eq 42 ]]; then
    ORACLE_ENC=$(cast abi-encode "constructor(address)" "$(printf '%s' "$FEED" | tr 'A-Z' 'a-z')" 2>/dev/null || echo "")
fi
# Lowercased arguments: cast refuses a mixed-case address whose checksum does
# not match. The vault constructor requires the account implementation to
# have code; the recorded implementation is a predicted address with no code
# at the pinned block, so the gas estimate substitutes a code-bearing
# placeholder (gas only, never a deployment argument).
VAULT_EST_IMPL="$ACCOUNT_IMPLEMENTATION"
if [[ "$(code_len "$VAULT_EST_IMPL")" -le 0 ]]; then
    info "account implementation $ACCOUNT_IMPLEMENTATION has no code at block $BLOCK (predicted address): the vault constructor requires code, so the creation gas estimate uses WETH $WETH as a placeholder argument (gas only)"
    VAULT_EST_IMPL="$WETH"
fi
VAULT_ARGS_OK=0
if [[ "$ORACLE" == 0x* && ${#ORACLE} -eq 42 && "$VAULT_EST_IMPL" == 0x* && ${#VAULT_EST_IMPL} -eq 42 ]]; then
    VAULT_ENC=$(cast abi-encode "constructor(address,address)" "$(printf '%s' "$ORACLE" | tr 'A-Z' 'a-z')" "$(printf '%s' "$VAULT_EST_IMPL" | tr 'A-Z' 'a-z')" 2>/dev/null || echo "")
    if [[ -n "$VAULT_ENC" && "$VAULT_ENC" == 0x* ]]; then
        VAULT_ARGS_OK=1
    fi
    VAULT_ENC="${VAULT_ENC#0x}"
fi
if [[ "$VAULT_ARGS_OK" -ne 1 ]]; then
    info "EWBWhaleVaultLifecycle constructor encoding = Unavailable (oracle $ORACLE, accountImplementation $VAULT_EST_IMPL)"
fi

TOTAL_GAS=0
GAS_KNOWN=1
estimate_create() { # label initcode
    local label="$1"
    local initcode="$2"
    local payload out
    if [[ -z "$initcode" || "$initcode" == "0x" ]]; then
        info "$label deployment gas estimate = Unavailable"
        GAS_KNOWN=0
        return 0
    fi
    payload=$(printf '{"from":"%s","data":"%s"}' "$DEPLOYER" "$initcode")
    if out=$(cast rpc eth_estimateGas "$payload" --rpc-url "$RPC_URL" 2>/dev/null); then
        out=$(clean "$out")
        if [[ "$out" == 0x* ]]; then
            out=$(cast to-dec "$out" 2>/dev/null || echo "")
        fi
        if [[ "$out" =~ ^[0-9]+$ ]]; then
            info "$label deployment gas estimate = $out"
            TOTAL_GAS=$((TOTAL_GAS + out))
            return 0
        fi
    fi
    info "$label deployment gas estimate = Unavailable"
    GAS_KNOWN=0
}

estimate_create "EWBTokenBoundAccount" "$TOKEN_CODE"
estimate_create "EWBCreditBridge" "$BRIDGE_CODE"
estimate_create "EWBFloorOracleFresh" "${ORACLE_CODE}${ORACLE_ENC#0x}"
estimate_create "EWBWhaleVaultLifecycle" "${VAULT_CODE}${VAULT_ENC#0x}"

GAS_PRICE=$(clean "$(cast gas-price --rpc-url "$RPC_URL" 2>/dev/null || echo Unavailable)")
DEPLOYER_BAL=$(clean "$(cast balance "$DEPLOYER" --rpc-url "$RPC_URL" --block "$BLOCK" 2>/dev/null || echo Unavailable)")
info "deployer $DEPLOYER ETH balance = $DEPLOYER_BAL"
info "gas price = $GAS_PRICE"
if [[ "$GAS_KNOWN" -eq 1 && "$GAS_PRICE" =~ ^[0-9]+$ && "$DEPLOYER_BAL" =~ ^[0-9]+$ ]]; then
    python3 - "$TOTAL_GAS" "$GAS_PRICE" "$DEPLOYER_BAL" <<'PY'
import sys
gas, price, bal = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])
cost = gas * price
print(f"INFO  total deployment gas estimate = {gas}")
print(f"INFO  deployment cost at this gas price = {cost} wei ({cost / 1e18:.9f} ETH)")
if bal >= cost:
    print(f"PASS  deployer ETH covers the four deployments ({bal - cost} wei spare)")
else:
    print(f"INFO  deployer ETH shortfall = {cost - bal} wei ({(cost - bal) / 1e18:.9f} ETH); fund before sending")
PY
else
    info "deployer ETH cover = Unavailable (gas estimate, gas price or balance unavailable)"
fi

echo ""
echo "-- Borrower BORROWER_ADDRESS --"
if [[ -z "$BORROWER_ADDRESS" ]]; then
    info "borrower address: not supplied"
else
    info "borrower USDC.balanceOf = $(word_to_dec "$(read_call "$USDC" 'balanceOf(address)(uint256)' "$BORROWER_ADDRESS")")"
    info "borrower ETH balance = $(cast balance "$BORROWER_ADDRESS" --rpc-url "$RPC_URL" --block "$BLOCK" 2>/dev/null || echo Unavailable)"
fi

echo ""
echo "-- Summary --"
echo "block: $BLOCK"
echo "timestamp: $TIMESTAMP"
echo "failures: $FAILS"

if [[ "$FAILS" -gt 0 ]]; then
    exit 1
fi
exit 0
