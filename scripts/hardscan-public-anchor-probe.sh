#!/usr/bin/env bash
set -euo pipefail

[[ "${PUBLIC_RPC_URL:-}" == https://ethereum-rpc.publicnode.com ]] || {
  echo "UNAVAILABLE: invalid public diagnostic endpoint"
  exit 1
}
rpc() { timeout 20s cast "$@" --rpc-url "$PUBLIC_RPC_URL"; }
[[ "$(rpc chain-id)" == 1 ]] || { echo "UNAVAILABLE: chain ID"; exit 1; }
snapshot=${1:-}
snapshot_hash=${2:-}
[[ "$snapshot" =~ ^[0-9]+$ && "$snapshot_hash" =~ ^0x[0-9a-fA-F]{64}$ ]] || {
  echo "UNAVAILABLE: invalid snapshot block or hash"
  exit 1
}
anchor=0x41c8b00093855785d3fb7C1dc1A4c8e5228e4fe9
for block in 26685509 "$snapshot"; do
  if [[ "$block" == 26685509 && "$block" != "$snapshot" ]]; then
    echo "Historical comparison only, not the current snapshot."
  fi
  echo "Anchor block $block"
  hash=$(rpc block "$block" --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["hash"])')
  [[ "$hash" =~ ^0x[0-9a-fA-F]{64}$ ]] || { echo "UNAVAILABLE: block hash"; exit 1; }
  if [[ "$block" == "$snapshot" && "${hash,,}" != "${snapshot_hash,,}" ]]; then
    echo "UNAVAILABLE: snapshot hash mismatch"
    exit 1
  fi
  echo "Block hash: $hash"
  code=$(rpc code "$anchor" --block "$block")
  [[ "$code" =~ ^0x([0-9a-fA-F]{2})+$ ]] || { echo "UNAVAILABLE: empty or invalid runtime code"; exit 1; }
  echo "Runtime hash: $(cast keccak "$code")"
  echo "Runtime bytes: $(( (${#code}-2)/2 ))"
  for kind in implementation admin beacon; do
    hash=$(cast keccak "eip1967.proxy.$kind")
    slot=$(python3 -c 'import sys; print(f"0x{int(sys.argv[1],16)-1:064x}")' "$hash")
    word=$(rpc storage "$anchor" "$slot" --block "$block")
    [[ "$word" =~ ^0x[0-9a-fA-F]{64}$ ]] || { echo "UNAVAILABLE: invalid $kind slot"; exit 1; }
    echo "$kind slot: $word"
    if [[ "$word" != "0x$(printf '%064d' 0)" && "$kind" != admin ]]; then
      target="0x${word: -40}"
      if [[ "$kind" == beacon ]]; then
        target=$(rpc call "$target" 'implementation()(address)' --block "$block")
      fi
      [[ "$target" =~ ^0x[0-9a-fA-F]{40}$ ]] || { echo "UNAVAILABLE: invalid implementation address"; exit 1; }
      impl=$(rpc code "$target" --block "$block")
      [[ "$impl" =~ ^0x([0-9a-fA-F]{2})+$ ]] || { echo "UNAVAILABLE: empty or invalid implementation"; exit 1; }
      echo "Target $target runtime hash $(cast keccak "$impl")"
    fi
  done
  if [[ "${code,,}" =~ ^0x363d3d373d3d3d363d73([0-9a-f]{40})5af43d82803e903d91602b57fd5bf3$ ]]; then
    target="0x${BASH_REMATCH[1]}"
    impl=$(rpc code "$target" --block "$block")
    [[ "$impl" =~ ^0x([0-9a-fA-F]{2})+$ ]] || { echo "UNAVAILABLE: empty or invalid clone implementation"; exit 1; }
    echo "Clone target $target runtime hash $(cast keccak "$impl")"
  fi
done
echo "DIAGNOSTIC ONLY: source, ABI and custom proxy paths require independent review. HOLD."
