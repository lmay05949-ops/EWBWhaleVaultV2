#!/usr/bin/env bash
# Read-only live gate, no private key or wallet approvals; does not prepare calldata for signing.
set -euo pipefail
: "${FORK_RPC_URL:?Set a read-only Mainnet RPC URL}"
RPC="$FORK_RPC_URL"
BLOCK="${FORK_BLOCK_NUMBER:-$(cast block-number --rpc-url "$RPC")}"
OWNER=0xc82A59594560A3010F336ebe2e9CC4794DCD46cf
COLLECTION=0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4
POOL=0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2
DEBT=0x72E95b8931767C79bA4EeE721354d6E99a61D004
DELTA=0x173ee583c3263fBe41ac08B25484E9798102C12D
MINTING=0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D
LEGACY_WHALE=0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529
HISTORICAL_DELEGATOR=0x0795B1EC50383C768F2e9B8A1e6CF87B83C9a5A0
V2_CALLBACK=0x6EF4276FC86d0Bf3DCC0321eeA18fbe6400e9D41
LEGACY_GATEWAY=0x44839adEFd73eAB2c0929267D996762107f7E452
if [[ "$(cast chain-id --rpc-url "$RPC")" != 1 ]]; then echo "HOLD: wrong chain"; exit 2; fi
echo "Pinned Mainnet read block: $BLOCK"
fail=0
for ID in 9332 9246 8949; do
  if HOLDER=$(cast call "$COLLECTION" 'ownerOf(uint256)(address)' "$ID" --block "$BLOCK" --rpc-url "$RPC"); then
    echo "Right $ID owner: $HOLDER"
    if [[ "${HOLDER,,}" != "${OWNER,,}" ]]; then echo "HOLD: ownership mismatch"; fail=1; fi
  else echo "HOLD: ownership read failed ($ID)"; fail=1; fi
  if STATUS=$(cast call "$COLLECTION" 'encumbrance(uint256)(address,uint256,address)' "$ID" --block "$BLOCK" --rpc-url "$RPC" 2>/dev/null); then
    echo "Right $ID collection encumbrance response: $STATUS"
    echo "Read response alone does not verify live enforcement semantics"
  else echo "HOLD: collection encumbrance hook unavailable or reverted for $ID"; fail=1; fi
done
for ACCOUNT in "$OWNER" "$DELTA" "$MINTING" "$HISTORICAL_DELEGATOR" "$V2_CALLBACK" "$LEGACY_GATEWAY"; do
  echo "Aave accountData (collateral, debt, available, threshold, LTV, HF) $ACCOUNT"
  cast call "$POOL" 'getUserAccountData(address)(uint256,uint256,uint256,uint256,uint256,uint256)' "$ACCOUNT" --block "$BLOCK" --rpc-url "$RPC" || fail=1
done
echo "Verified legacy Minting Rights Vault ABI reads: $MINTING"
for SIG in 'owner()(address)' 'BALLET_WALLET()(address)' 'whaleVault()(address)' 'deltaVault()(address)' 'AAVE_V3_POOL()(address)' 'paused()(bool)' 'creditCount()(uint256)' 'totalBorrowed()(uint256)' 'totalRepaid()(uint256)' 'getAavePosition()(uint256,uint256,uint256,uint256)' 'vaultStats()(uint256,uint256,uint256,uint256)'; do
  echo "$SIG"
  cast call "$MINTING" "$SIG" --block "$BLOCK" --rpc-url "$RPC" || fail=1
done
echo "Historical gateway current delegator and destination (not a verified lending offer):"
cast call "$LEGACY_GATEWAY" 'delegator()(address)' --block "$BLOCK" --rpc-url "$RPC" || fail=1
cast call "$LEGACY_GATEWAY" 'DELTA_VAULT()(address)' --block "$BLOCK" --rpc-url "$RPC" || fail=1
for ACCOUNT in "$HISTORICAL_DELEGATOR" "$V2_CALLBACK"; do
  echo "Historical USDC borrowAllowance $ACCOUNT -> $LEGACY_GATEWAY:"
  cast call "$DEBT" 'borrowAllowance(address,address)(uint256)' "$ACCOUNT" "$LEGACY_GATEWAY" --block "$BLOCK" --rpc-url "$RPC" || fail=1
done
echo "Legacy WhaleVault tiersLocked:"
cast call "$LEGACY_WHALE" 'tiersLocked()(bool)' --block "$BLOCK" --rpc-url "$RPC" || fail=1
echo "Legacy WhaleVault lockCount:"
cast call "$LEGACY_WHALE" 'lockCount()(uint256)' --block "$BLOCK" --rpc-url "$RPC" || fail=1
for ID in 9332 9246 8949; do
  echo "Legacy tier assignment for right $ID:"
  cast call "$LEGACY_WHALE" 'tokenTiers(uint256)(uint8,bool)' "$ID" --block "$BLOCK" --rpc-url "$RPC" || fail=1
  echo "Legacy lock check for right $ID:"
  if LOCKED=$(cast call "$LEGACY_WHALE" 'isMintingRightLocked(uint256)(bool)' "$ID" --block "$BLOCK" --rpc-url "$RPC"); then
    echo "isMintingRightLocked: $LOCKED"
    if [[ "$LOCKED" != true ]]; then echo "HOLD: right is not locked in this legacy vault"; fail=1; fi
  else echo "HOLD: legacy lock read failed"; fail=1; fi
  if LOCK=$(cast call "$LEGACY_WHALE" 'tokenIdToLockId(uint256)(uint256)' "$ID" --block "$BLOCK" --rpc-url "$RPC"); then
    echo "tokenIdToLockId: $LOCK"
    if [[ "$LOCK" != 0 ]]; then
      echo "lockToCredit:"
      cast call "$MINTING" 'lockToCredit(uint256)(uint256)' "$LOCK" --block "$BLOCK" --rpc-url "$RPC" || fail=1
    fi
  else echo "HOLD: legacy lock mapping read failed"; fail=1; fi
done
echo "Legacy configured face calculation (not reserve collateral):"
cast call "$LEGACY_WHALE" 'calculateFaceValue(uint256[])(uint256,uint256)' '[9332,9246,8949]' --block "$BLOCK" --rpc-url "$RPC" || fail=1
echo "Legacy path is self-borrowing (onBehalfOf=minting vault per verified source), not the third-party delegated facility. No WETH transfer to the legacy vault and no borrow call."

# User-provided public candidate address. Its ownership and consent are NOT inferred.
CANDIDATE_FUNDER=0x2D680db489086a45b2958CaE5BA19E4CF1d93042
WETH=0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2
WSTETH=0x7f39C581F595B53c5cb19bD0b3f8dA6c935E2Ca0
USDC=0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48
echo "User-supplied candidate (authority not verified): $CANDIDATE_FUNDER"
echo "Candidate deployed code length (hex characters):"
CODE=$(cast code "$CANDIDATE_FUNDER" --block "$BLOCK" --rpc-url "$RPC")
echo "${#CODE}"
echo "Candidate runtime hash:"
cast keccak "$CODE"
echo "Candidate runtime selector extraction (inferred, not a verified ABI):"
cast selectors "$CODE" || cast disassemble "$CODE" | grep -i PUSH4 || true
echo "Candidate known signature matches (static selector candidates, not verified behavior):"
for SIG in 'owner()' 'whaleVault()' 'deltaVault()' 'creditBridge()' 'vault()' 'controller()' 'policy()' 'AAVE_V3_POOL()' 'POOL()' 'USDC()' 'WETH()' 'BALLET_WALLET()' 'getAavePosition()' 'borrowUSDC(uint256,uint256[],uint256)' 'repayUSDC(uint256,uint256)' 'autoRepay(uint256,uint256)' 'approveDelegation(address,uint256)' 'borrowAllowance(address,address)' 'onLock(uint256,uint256)' 'onUnlock(uint256)' 'encumber(uint256,uint256,address)' 'encumbrance(uint256)' 'releaseRight(uint256,uint256)' 'lockAndMint(bytes32)' 'rightsEnforcementVerified()' 'claimAccountLien(uint256,address,uint256,bytes)' 'claimLien(address,uint256,bytes)' 'execute(address,uint256,bytes,uint8)' 'token()' 'lockCount()' 'creditCount()' 'fund()' 'bridgeBalance()' 'getUserAccountData(address)' 'getLock(uint256)' 'lockMintingRights(uint256[],string,uint256)' 'release()'; do
  SEL=$(cast sig "$SIG")
  if [[ "${CODE,,}" == *"${SEL:2}"* ]]; then echo "$SEL $SIG (byte sequence present; may be call target/data rather than callable entrypoint)"; fi
done
echo "Candidate read-only controller getters:"
for SIG in 'owner()(address)' 'whaleVault()(address)' 'deltaVault()(address)' 'creditBridge()(address)' 'vault()(address)' 'controller()(address)' 'policy()(address)' 'AAVE_V3_POOL()(address)' 'POOL()(address)' 'USDC()(address)' 'WETH()(address)' 'BALLET_WALLET()(address)' 'getAavePosition()(uint256,uint256,uint256,uint256)' 'rightsEnforcementVerified()(bool)' 'creditCount()(uint256)' 'lockCount()(uint256)' 'bridgeBalance()(uint256)'; do
  echo "$SIG:"
  cast call "$CANDIDATE_FUNDER" "$SIG" --block "$BLOCK" --rpc-url "$RPC" 2>/dev/null || echo "No response / reverted"
done
echo "Candidate EIP-1967 implementation/admin storage (not proof of proxy semantics):"
cast storage "$CANDIDATE_FUNDER" 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc --block "$BLOCK" --rpc-url "$RPC" || true
cast storage "$CANDIDATE_FUNDER" 0xb53127684a568b3173ae13b9f8a6016e243e63b6e8ee1178d6a717850b5d6103 --block "$BLOCK" --rpc-url "$RPC" || true
echo "WhaleVault pointer cross-check for candidate (direct links only):"
for VAULT in "$LEGACY_WHALE" 0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08; do
  echo "WhaleVault $VAULT:"
  for SIG in 'owner()(address)' 'creditBridge()(address)' 'deltaVault()(address)' 'oracle()(address)'; do
    echo "$SIG:"
    cast call "$VAULT" "$SIG" --block "$BLOCK" --rpc-url "$RPC" 2>/dev/null || echo "No response / reverted"
  done
done
echo "Candidate native ETH balance (wei):"
cast balance "$CANDIDATE_FUNDER" --block "$BLOCK" --rpc-url "$RPC" || fail=1
for TOKEN in "$WETH" "$WSTETH" "$USDC"; do
  echo "Candidate ERC20 balance $TOKEN:"
  cast call "$TOKEN" 'balanceOf(address)(uint256)' "$CANDIDATE_FUNDER" --block "$BLOCK" --rpc-url "$RPC" || fail=1
done
echo "Candidate Aave getUserAccountData (collateral,debt,available,threshold,LTV,HF):"
cast call "$POOL" 'getUserAccountData(address)(uint256,uint256,uint256,uint256,uint256,uint256)' "$CANDIDATE_FUNDER" --block "$BLOCK" --rpc-url "$RPC" || fail=1
echo "Candidate Aave USDC variable debt:"
cast call "$DEBT" 'balanceOf(address)(uint256)' "$CANDIDATE_FUNDER" --block "$BLOCK" --rpc-url "$RPC" || fail=1
for TARGET in "$MINTING" "$LEGACY_GATEWAY" "$V2_CALLBACK" "$DELTA"; do
  echo "Candidate USDC borrowAllowance -> $TARGET:"
  cast call "$DEBT" 'borrowAllowance(address,address)(uint256)' "$CANDIDATE_FUNDER" "$TARGET" --block "$BLOCK" --rpc-url "$RPC" || fail=1
done
echo "Candidate record is a balance and allowance read only; no consent, position acceptance, or facility address is proven."

# Revenue Router ABI supplied by owner. Ledger totals and estimates are not cash or Aave collateral.
ROUTER=0xC810418CFB38E4b6cfE7Cc0ACb1bb4d0CF318c80
echo "Revenue Router read-only checks: $ROUTER"
for SIG in 'owner()(address)' 'BALLET_WALLET()(address)' 'SPV_TREASURY()(address)' 'EWB_CONTRACT()(address)' 'TBA_REGISTRY()(address)' 'deltaVault()(address)' 'mintingVault()(address)' 'paused()(bool)' 'getIncomeHistoryCount()(uint256)' 'getTotalIncome()(uint256,uint256,uint256,uint256)' 'getAnnualEstimates()(uint256,uint256,uint256,uint256)' 'estimatedAnnualPrivatePool()(uint256)'; do
  echo "$SIG:"
  cast call "$ROUTER" "$SIG" --block "$BLOCK" --rpc-url "$RPC" 2>/dev/null || echo "Unavailable or reverted"
done
for STREAM in 0 1 2 3 4; do
  echo "Router stream $STREAM totalReceived / totalDistributed (raw ledger units):"
  cast call "$ROUTER" 'totalReceived(uint8)(uint256)' "$STREAM" --block "$BLOCK" --rpc-url "$RPC" 2>/dev/null || echo "Unavailable"
  cast call "$ROUTER" 'totalDistributed(uint8)(uint256)' "$STREAM" --block "$BLOCK" --rpc-url "$RPC" 2>/dev/null || echo "Unavailable"
done
for ID in 9332 9246 8949; do
  echo "Router tokenTBA and split for $ID:"
  cast call "$ROUTER" 'tokenTBA(uint256)(address)' "$ID" --block "$BLOCK" --rpc-url "$RPC" 2>/dev/null || echo "Unavailable"
  cast call "$ROUTER" 'tbaSplitBps(uint256)(uint256)' "$ID" --block "$BLOCK" --rpc-url "$RPC" 2>/dev/null || echo "Unavailable"
done
echo "Actual Router ETH balance (wei):"
cast balance "$ROUTER" --block "$BLOCK" --rpc-url "$RPC" || echo "Unavailable"
for TOKEN in "$WETH" "$WSTETH" "$USDC" 0xae7ab96520DE3A18E5e111B5EaAb095312D7fE84; do
  echo "Actual Router ERC20 balance $TOKEN:"
  cast call "$TOKEN" 'balanceOf(address)(uint256)' "$ROUTER" --block "$BLOCK" --rpc-url "$RPC" 2>/dev/null || echo "Unavailable"
done
echo "Router history/estimates may use mixed assets; no inferred dollar value, future yield or liquidity."

# Selected route: existing Delta Neutral Vault -> new facility -> native Circle USDC.
# Do not substitute another borrowing account or count deed face value as Aave collateral.
echo "=== SELECTED DELTA / CIRCLE USDC ROUTE ==="
echo "Delegator: $DELTA; beneficiary: $OWNER; first draw: 10000000000 USDC base units"
RAW=$(cast call "$POOL" 'getUserAccountData(address)' "$DELTA" --block "$BLOCK" --rpc-url "$RPC")
PROVIDER=$(cast call "$POOL" 'ADDRESSES_PROVIDER()(address)' --block "$BLOCK" --rpc-url "$RPC")
ORACLE=$(cast call "$PROVIDER" 'getPriceOracle()(address)' --block "$BLOCK" --rpc-url "$RPC")
PRICE=$(cast call "$ORACLE" 'getAssetPrice(address)' "$USDC" --block "$BLOCK" --rpc-url "$RPC")
BASE=$(cast call "$ORACLE" 'BASE_CURRENCY_UNIT()' --block "$BLOCK" --rpc-url "$RPC")
if ! python3 - "$RAW" "$PRICE" "$BASE" <<'PY'
import sys
raw, price, base = sys.argv[1:]
h = raw.removeprefix("0x")
assert len(h) == 6 * 64, "Unexpected accountData width"
collateral, debt, available, threshold, ltv, hf = [int(h[i:i+64], 16) for i in range(0,len(h),64)]
price, base = int(price,16), int(base,16)
assert price > 0 and base > 0, "Invalid oracle reading"
# 10,000 whole USDC at oracle price in Aave base-currency units.
new_debt = debt + 10000 * price
projected = collateral * threshold * 10**18 // (10000 * new_debt)
print(f"Delta collateral base units: {collateral}; debt: {debt}; available: {available}; base unit: {base}")
print(f"USDC price base units: {price}; projected HF (1e18): {projected}")
if not (collateral > 0 and debt == 0 and available >= 10000 * price and projected >= 15 * 10**17):
    print("HOLD: Delta does not meet first-draw collateral/debt/headroom/HF gates")
    sys.exit(2)
print("Collateral arithmetic passes only; funding authority and live simulation still required.")
PY
then fail=1; fi
echo "Delta deployed runtime selector hints (not proof of a callable or authorised path):"
DELTA_CODE=$(cast code "$DELTA" --block "$BLOCK" --rpc-url "$RPC")
for SIG in 'approveDelegation(address,uint256)' 'delegationWithSig(address,address,uint256,uint256,uint8,bytes32,bytes32)' 'acceptFunding()' 'execute(address,uint256,bytes,uint8)' 'execute(address,uint256,bytes)' 'borrow(address,uint256,uint256,uint16,address)'; do
  SEL=$(cast sig "$SIG")
  if [[ "${DELTA_CODE,,}" == *"${SEL:2}"* ]]; then echo "$SIG: byte sequence present; verify source and caller permissions"; else echo "$SIG: selector not found (not conclusive)"; fi
done
echo "HOLD: prove an authorised Delta call to facility.acceptFunding and USDC variableDebt.approveDelegation before signing."
FUNDER="${EWB_FUNDER:-$DELTA}"
FACILITY="${EWB_FACILITY:-}"
if [[ "${FUNDER,,}" != "${DELTA,,}" ]]; then
  echo "HOLD: selected delegator must be the Delta Neutral Vault"; exit 2
fi
if [[ -z "$FACILITY" ]]; then
  echo "HOLD: no verified deployed Delta-backed facility address supplied"
  fail=1
else
  for ADDRESS in "$FUNDER" "$FACILITY"; do
    if ! [[ "$ADDRESS" =~ ^0x[0-9a-fA-F]{40}$ ]] || [[ "${ADDRESS,,}" == 0x0000000000000000000000000000000000000000 ]]; then
      echo "HOLD: invalid address"; exit 2
    fi
  done
  if [[ "$(cast code "$FACILITY" --block "$BLOCK" --rpc-url "$RPC")" == 0x ]]; then
    echo "HOLD: facility not deployed"; fail=1
  else
    echo "Proposed funder (must be independently verified): $FUNDER"
    for SIG in 'delegator()(address)' 'accepted()(bool)' 'issuer()(address)' 'closed()(bool)' 'FIRST_DRAW()(uint256)' 'USDC()(address)'; do
      echo "$SIG:"; cast call "$FACILITY" "$SIG" --block "$BLOCK" --rpc-url "$RPC" || fail=1
    done
    cast call "$POOL" 'getUserAccountData(address)(uint256,uint256,uint256,uint256,uint256,uint256)' "$FUNDER" --block "$BLOCK" --rpc-url "$RPC" || fail=1
    cast call "$DEBT" 'borrowAllowance(address,address)(uint256)' "$FUNDER" "$FACILITY" --block "$BLOCK" --rpc-url "$RPC" || fail=1
    echo "HOLD: these informational reads do not prove verified facility bytecode, collateral sufficiency, lender agreement or legal title"
    fail=1
  fi
fi
echo "MAINNET HOLD: no live transaction or executable drawdown verified."
# Exit nonzero to make the live gate visible, never an apparent pass.
exit 2
