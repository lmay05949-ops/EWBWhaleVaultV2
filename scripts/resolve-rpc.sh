#!/usr/bin/env bash
# Fail-closed resolver for an Ethereum Mainnet JSON-RPC endpoint.
#
# Modes:
#   scripts/resolve-rpc.sh auto
#       Picks a fork block 10 below the endpoint's head so a full node without
#       archive state is enough, then exports FORK_BLOCK_NUMBER/FORK_BLOCK_HASH.
#   scripts/resolve-rpc.sh <pinned-block-number> <pinned-block-hash>
#       Requires that exact pinned header and genuine archive state at it.
#
# The workflow passes the repository's RPC secrets in the environment. Every
# authenticated candidate is probed before any public endpoint; public
# endpoints are never assumed to work (PublicNode refuses archive reads
# without a personal token). A URL or key is never printed: probes report the
# candidate NAME only.
set -euo pipefail

MODE="${1:?usage: resolve-rpc.sh auto | <block> <hash>}"
if [ "$MODE" = "auto" ]; then
  PINNED_BLOCK=""
  PINNED_HASH=""
else
  PINNED_BLOCK="$MODE"
  PINNED_HASH="$(printf '%s' "${2:?pinned fork block hash required}" | tr 'A-F' 'a-f')"
fi

python3 - "$PINNED_BLOCK" "$PINNED_HASH" <<'PY'
import json, os, sys, urllib.request

pinned_block = sys.argv[1]
pinned_hash = sys.argv[2]
WETH = "0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2"
# aEthWETH holds WETH, so its balance proves historical eth_call state is readable.
WETH_HOLDER = "0x4d5F47FA6A74757f35C14fD3a6Ef8E3C9BC514E8"
CALL_DATA = "0x70a08231" + "000000000000000000000000" + WETH_HOLDER[2:].lower()
ARCHIVE_OFFSET = 10

candidates = []
seen = set()


def add(label, url):
    url = (url or "").strip()
    if not url or url in seen:
        return
    seen.add(url)
    candidates.append((label, url))


def first(*names):
    for name in names:
        value = (os.environ.get(name) or "").strip()
        if value:
            return value
    return ""


alchemy_key = first("ALCHEMY_API_KEY", "ALCHEMY_KEY", "ALCHEMY_MAINNET_API_KEY")
if alchemy_key:
    print("secret present: ALCHEMY_API_KEY")
    add("secret:ALCHEMY_API_KEY", "https://eth-mainnet.g.alchemy.com/v2/" + alchemy_key)
for name in ("MAINNET_FORK_RPC", "ALCHEMY_MAINNET_RPC_URL", "MAINNET_RPC_URL",
             "ETH_RPC_URL", "FORK_RPC_URL", "ARCHIVE_RPC_URL", "ALCHEMY_RPC_URL",
             "RPC_URL", "RPC"):
    value = (os.environ.get(name) or "").strip()
    if value:
        print("secret present: " + name)
    add("secret:" + name, value)
# Public fallbacks, most reliable recent-state node first. PublicNode needs a
# token for archive reads (fine for auto mode); the archive candidates are
# probed before the rate-limited drpc, which stays last.
add("public:publicnode", "https://ethereum-rpc.publicnode.com")
add("public:llamarpc", "https://eth.llamarpc.com")
add("public:merkle", "https://eth.merkle.io")
add("public:publicnode-alt", "https://ethereum.publicnode.com")
add("public:blastapi", "https://eth-mainnet.public.blastapi.io")
add("public:blockpi", "https://ethereum.blockpi.network/v1/rpc/public")
add("public:payload", "https://rpc.payload.de")
add("public:cloudflare", "https://cloudflare-eth.com")
add("public:flashbots", "https://rpc.flashbots.net")
add("public:drpc", "https://eth.drpc.org")

if not candidates:
    raise SystemExit("FAIL_CLOSED: no RPC secret or fallback candidate is available")


def rpc(url, method, params):
    body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode()
    request = urllib.request.Request(
        url, data=body,
        headers={"Content-Type": "application/json", "User-Agent": "ewb-ci-rpc-probe/1"})
    with urllib.request.urlopen(request, timeout=20) as response:
        payload = json.load(response)
    if not isinstance(payload, dict) or payload.get("error") or payload.get("result") is None:
        raise ValueError("rpc error")
    return payload["result"]


def probe(url):
    if not url.startswith("https://"):
        raise ValueError("not https")
    if rpc(url, "eth_chainId", []) != "0x1":
        raise ValueError("not mainnet")
    if rpc(url, "eth_chainId", []) != "0x1":
        raise ValueError("unstable endpoint")
    if pinned_block:
        number = int(pinned_block)
    else:
        head = int(rpc(url, "eth_blockNumber", []), 16)
        if head <= ARCHIVE_OFFSET:
            raise ValueError("head too low")
        number = head - ARCHIVE_OFFSET
    tag = hex(number)
    header = rpc(url, "eth_getBlockByNumber", [tag, False])
    if not isinstance(header, dict) or not isinstance(header.get("hash"), str):
        raise ValueError("block header unavailable")
    header_hash = header["hash"].lower()
    if pinned_hash and header_hash != pinned_hash:
        raise ValueError("pinned header mismatch")
    code = rpc(url, "eth_getCode", [WETH, tag])
    if not isinstance(code, str) or not code.startswith("0x") or len(code) < 4:
        raise ValueError("no code at fork block")
    balance = rpc(url, "eth_call", [{"to": WETH, "data": CALL_DATA}, tag])
    if not isinstance(balance, str) or len(balance) != 66 or int(balance, 16) == 0:
        raise ValueError("no eth_call state at fork block")
    return number, header_hash


chosen = None
for label, url in candidates:
    try:
        number, header_hash = probe(url)
    except ValueError as error:
        print("probe failed for " + label + ": " + str(error)[:80])
        continue
    except Exception as error:  # never print a URL or key
        print("probe failed for " + label + ": " + type(error).__name__)
        continue
    print("selected RPC candidate " + label + " at block " + str(number))
    chosen = (url, number, header_hash)
    break

if chosen is None:
    raise SystemExit(
        "FAIL_CLOSED: no Ethereum Mainnet RPC answered at the fork block; "
        "set MAINNET_RPC_URL or ALCHEMY_MAINNET_RPC_URL (or ALCHEMY_API_KEY)")

env_file = os.environ.get("GITHUB_ENV")
if env_file:
    with open(env_file, "a") as handle:
        for name in ("RPC_URL", "MAINNET_RPC_URL", "FORK_RPC_URL", "MAINNET_FORK_RPC"):
            handle.write("%s=%s\n" % (name, chosen[0]))
        if not pinned_block:
            handle.write("FORK_BLOCK_NUMBER=%d\n" % chosen[1])
            handle.write("FORK_BLOCK_HASH=%s\n" % chosen[2])
        handle.write("EWB_RPC_RESOLVED=true\n")
else:
    print(chosen[0])
PY
