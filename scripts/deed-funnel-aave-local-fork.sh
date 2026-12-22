#!/usr/bin/env bash
# Real Aave protocol bytecode on a disposable LOCAL Anvil fork. No real assets
# or keys used. Separate protocol leg, NOT the deed-facility end-to-end proof.
set -euo pipefail
: "${FORK_RPC_URL:?Set Mainnet fork read endpoint}"
: "${FORK_BLOCK_NUMBER:?Pin fork block}"
LOCAL=http://127.0.0.1:18545
FUND=0x7000000000000000000000000000000000000001
DELEGATEE=0x7000000000000000000000000000000000000002
RECIPIENT=0x7000000000000000000000000000000000000003
POOL=0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2
WETH=0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2
USDC=0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48
DEBT=0x72E95b8931767C79bA4EeE721354d6E99a61D004
anvil --fork-url "$FORK_RPC_URL" --fork-block-number "$FORK_BLOCK_NUMBER" --chain-id 31337 --host 127.0.0.1 --port 18545 > anvil-deed-funnel.log 2>&1 &
PID=$!
trap 'kill "$PID" 2>/dev/null || true' EXIT
for i in {1..40}; do
  if [[ "$(cast chain-id --rpc-url "$LOCAL" 2>/dev/null || true)" == 31337 ]]; then break; fi
  if ! kill -0 "$PID" 2>/dev/null; then echo "Anvil exited during initialization"; tail -30 anvil-deed-funnel.log; exit 1; fi
  sleep 1
done
# All writes use hardcoded loopback and a non-Mainnet chain ID. Never send to RPC above.
[[ "$(cast chain-id --rpc-url "$LOCAL" 2>/dev/null || true)" == 31337 ]] || { echo "Local fork unavailable"; tail -30 anvil-deed-funnel.log; exit 1; }
[[ "$(cast code "$POOL" --rpc-url "$LOCAL")" != 0x ]] || { echo "Missing Pool"; exit 1; }
echo "Local fork 31337 at upstream block $FORK_BLOCK_NUMBER; synthetic addresses only."
for ADDRESS in "$FUND" "$DELEGATEE" "$RECIPIENT"; do
  cast rpc --rpc-url "$LOCAL" anvil_impersonateAccount "$ADDRESS" >/dev/null
  cast rpc --rpc-url "$LOCAL" anvil_setBalance "$ADDRESS" "$(cast to-hex 60000000000000000000)" >/dev/null
done
send() {
  local from="$1"; shift
  cast send --rpc-url "$LOCAL" --unlocked --from "$from" "$@" >/dev/null
}
readnum() { cast call "$@" --rpc-url "$LOCAL" | awk 'NR==1{print $1}'; }
[[ "$(readnum "$DEBT" 'balanceOf(address)(uint256)' "$FUND")" == 0 ]] || { echo "Unexpected existing debt"; exit 1; }
before=$(readnum "$USDC" 'balanceOf(address)(uint256)' "$RECIPIENT")
send "$FUND" "$WETH" 'deposit()' --value 50ether
send "$FUND" "$WETH" 'approve(address,uint256)' "$POOL" 50000000000000000000
send "$FUND" "$POOL" 'supply(address,uint256,address,uint16)' "$WETH" 50000000000000000000 "$FUND" 0
echo "Fork-only supplied 50 synthetic WETH; actual Pool bytecode."
send "$FUND" "$DEBT" 'approveDelegation(address,uint256)' "$DELEGATEE" 10000000000
send "$DELEGATEE" "$POOL" 'borrow(address,uint256,uint256,uint16,address)' "$USDC" 10000000000 2 0 "$FUND"
send "$DELEGATEE" "$USDC" 'transfer(address,uint256)' "$RECIPIENT" 10000000000
after=$(readnum "$USDC" 'balanceOf(address)(uint256)' "$RECIPIENT")
owed=$(readnum "$DEBT" 'balanceOf(address)(uint256)' "$FUND")
allowance=$(readnum "$DEBT" 'borrowAllowance(address,address)(uint256)' "$FUND" "$DELEGATEE")
hf=$(cast call "$POOL" 'getUserAccountData(address)(uint256,uint256,uint256,uint256,uint256,uint256)' "$FUND" --rpc-url "$LOCAL" | awk 'NR==6{print $1}')
python3 - "$before" "$after" "$owed" "$allowance" "$hf" <<'PY'
import sys
before, after, owed, allowance, hf = map(int, sys.argv[1:])
assert after - before == 10_000_000_000, "USDC payout delta"
assert owed >= 9_999_999_998, "debt not booked"
assert allowance <= 2, "allowance not consumed"
assert hf >= 15 * 10**17, "health factor below floor"
print(f"PASS real protocol leg on synthetic local fork: payout={after-before}, debt={owed}, remaining allowance={allowance}, hf={hf}")
PY
send "$RECIPIENT" "$USDC" 'approve(address,uint256)' "$POOL" 5000000000
send "$RECIPIENT" "$POOL" 'repay(address,uint256,uint256,address)' "$USDC" 5000000000 2 "$FUND"
residual=$(readnum "$DEBT" 'balanceOf(address)(uint256)' "$FUND")
python3 - "$owed" "$residual" <<'PY'
import sys
before, after = map(int, sys.argv[1:])
assert 0 < after < before, "partial repayment failed"
print(f"PASS partial repayment: remaining variable debt={after}")
PY
echo "Separate real Aave protocol leg only. No deed activated, no full repayment assertion, no Mainnet transaction."
