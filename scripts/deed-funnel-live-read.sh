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
for ACCOUNT in "$OWNER" "$DELTA"; do
  echo "Aave accountData (collateral, debt, available, threshold, LTV, HF) $ACCOUNT"
  cast call "$POOL" 'getUserAccountData(address)(uint256,uint256,uint256,uint256,uint256,uint256)' "$ACCOUNT" --block "$BLOCK" --rpc-url "$RPC" || fail=1
done
FUNDER="${EWB_FUNDER:-}"
FACILITY="${EWB_FACILITY:-}"
if [[ -z "$FUNDER" || -z "$FACILITY" ]]; then
  echo "HOLD: no verified deployed facility and independently accepted funded delegator supplied"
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
    cast call "$POOL" 'getUserAccountData(address)(uint256,uint256,uint256,uint256,uint256,uint256)' "$FUNDER" --block "$BLOCK" --rpc-url "$RPC" || fail=1
    cast call "$DEBT" 'borrowAllowance(address,address)(uint256)' "$FUNDER" "$FACILITY" --block "$BLOCK" --rpc-url "$RPC" || fail=1
    echo "HOLD: these informational reads do not prove verified facility bytecode, collateral sufficiency, lender agreement or legal title"
    fail=1
  fi
fi
echo "MAINNET HOLD: no live transaction or executable drawdown verified."
# Exit nonzero to make the live gate visible, never an apparent pass.
exit 2
