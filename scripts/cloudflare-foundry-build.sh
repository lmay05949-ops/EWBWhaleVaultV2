#!/usr/bin/env bash
# Build step for Cloudflare Workers Builds (root directory: adapter-deploy).
# Installs Foundry, compiles the contracts, and proves the fresh Foundry build
# of EWBLienSettlementAdapter matches the recorded creation bytecode (the same
# bytecode the deploy Worker serves). Read-only: no deployment, no signing,
# no broadcast.
set -euo pipefail
cd "$(dirname "$0")/.."

export PATH="$HOME/.foundry/bin:$PATH"
if ! command -v forge >/dev/null 2>&1; then
  curl -L https://foundry.paradigm.xyz | bash
  export PATH="$HOME/.foundry/bin:$PATH"
  foundryup
fi
forge --version
forge build

BYTECODE=$(forge inspect contracts/EWBLienSettlementAdapter.sol:EWBLienSettlementAdapter bytecode)
node - "$BYTECODE" <<'NODE'
import { readFileSync } from 'node:fs';
const built = String(process.argv[2] || '').trim().toLowerCase();
let recorded = readFileSync('deploy/creation-bytecode/EWBLienSettlementAdapter.hex', 'utf8').trim().toLowerCase();
if (!recorded.startsWith('0x')) recorded = '0x' + recorded;
if (!built.startsWith('0x') || built !== recorded) {
  console.error('FAIL_CLOSED: fresh Foundry build does not match deploy/creation-bytecode/EWBLienSettlementAdapter.hex');
  process.exit(1);
}
console.log('PASS: fresh Foundry build matches the recorded creation bytecode (' + ((built.length - 2) / 2) + ' bytes)');
NODE

node --test adapter-deploy/test/*.test.mjs
echo "Cloudflare Foundry build OK"
