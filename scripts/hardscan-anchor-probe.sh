#!/usr/bin/env bash
set -euo pipefail
set +x
: "${FORK_RPC_URL:?Authenticated archive RPC required}"
[[ "$FORK_RPC_URL" == https://* && ! "$FORK_RPC_URL" =~ [[:space:]] ]] || { echo "BLOCKED: invalid RPC configuration"; exit 1; }
rpc() { cast "$@" --rpc-url "$FORK_RPC_URL" 2>/dev/null; }
[[ "$(rpc chain-id)" == 1 ]] || { echo "BLOCKED: chain ID"; exit 1; }
latest=$(rpc block-number) || { echo "BLOCKED: latest block"; exit 1; }
anchor=0x41c8b00093855785d3fb7C1dc1A4c8e5228e4fe9
for block in 26685509 "$latest"; do
  echo "Block $block"
  rpc block "$block" --json | python3 -c 'import json,sys; print("Block hash:",json.load(sys.stdin)["hash"])'
  code=$(rpc code "$anchor" --block "$block") || { echo "BLOCKED: code read"; exit 1; }
  [[ "$code" =~ ^0x([0-9a-fA-F]{2})+$ ]] || { echo "BLOCKED: empty or invalid runtime code"; exit 1; }
  echo "Runtime hash: $(cast keccak "$code")"
  echo "Runtime bytes: $(( (${#code}-2)/2 ))"
  for kind in implementation admin beacon; do
    hash=$(cast keccak "eip1967.proxy.$kind")
    slot=$(python3 -c 'import sys; print(f"0x{int(sys.argv[1],16)-1:064x}")' "$hash")
    word=$(rpc storage "$anchor" "$slot" --block "$block") || { echo "BLOCKED: slot read $kind"; exit 1; }
    [[ "$word" =~ ^0x[0-9a-fA-F]{64}$ ]] || exit 1
    echo "$kind slot: $word"
    if [[ "$word" != "0x$(printf '%064d' 0)" && "$kind" != admin ]]; then
      target="0x${word: -40}"
      if [[ "$kind" == beacon ]]; then
        target=$(rpc call "$target" 'implementation()(address)' --block "$block") || { echo "BLOCKED: beacon resolution"; exit 1; }
      fi
      impl=$(rpc code "$target" --block "$block") || exit 1
      [[ "$impl" != 0x ]] || { echo "BLOCKED: empty implementation"; exit 1; }
      echo "Target $target runtime hash $(cast keccak "$impl")"
    fi
  done
  if [[ "${code,,}" =~ ^0x363d3d373d3d3d363d73([0-9a-f]{40})5af43d82803e903d91602b57fd5bf3$ ]]; then
    target="0x${BASH_REMATCH[1]}"
    impl=$(rpc code "$target" --block "$block") || exit 1
    [[ "$impl" != 0x ]] || exit 1
    echo "Clone target $target runtime hash $(cast keccak "$impl")"
  fi
done
echo "Diagnostic only: source, ABI, custom proxy paths and RPC authentication provenance require review. HOLD."
