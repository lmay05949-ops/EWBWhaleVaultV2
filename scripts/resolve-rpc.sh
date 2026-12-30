#!/usr/bin/env bash
# Fail-closed resolver for an archive-capable Ethereum Mainnet JSON-RPC endpoint.
#
# The workflow passes the repository's RPC secrets in the environment. This
# script probes every authenticated candidate at the pinned fork block and
# exports the first one that really serves archive state; public endpoints are
# probed only after every secret and are never assumed to work (PublicNode
# refuses archive reads without a personal token). A URL or key is never
# printed: probes report the candidate NAME only.
#
# Usage: scripts/resolve-rpc.sh <pinned-block-number> <pinned-block-hash>
set -euo pipefail

PINNED_BLOCK="${1:?pinned fork block number required}"
PINNED_HASH="$(printf '%s' "${2:?pinned fork block hash required}" | tr 'A-F' 'a-f')"

python3 - "$PINNED_BLOCK" "$PINNED_HASH" <<'PY'
import json, os, sys, urllib.request

block_number = int(sys.argv[1])
pinned_hash = sys.argv[2]
block_tag = hex(block_number)
WETH = "0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2"
# aEthWETH holds WETH, so its balance proves historical eth_call state is readable.
WETH_HOLDER = "0x4d5F47FA6A74757f35C14fD3a6Ef8E3C9BC514E8"
CALL_DATA = "0x70a08231" + "000000000000000000000000" + WETH_HOLDER[2:].lower()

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
    add("secret:ALCHEMY_API_KEY", "https://eth-mainnet.g.alchemy.com/v2/" + alchemy_key)
for name in ("MAINNET_FORK_RPC", "ALCHEMY_MAINNET_RPC_URL", "MAINNET_RPC_URL",
             "ETH_RPC_URL", "FORK_RPC_URL", "ARCHIVE_RPC_URL", "ALCHEMY_RPC_URL",
             "RPC_URL", "RPC"):
    add("secret:" + name, os.environ.get(name, ""))
# Public fallbacks. cloudflare-eth answers archive eth_getCode but returns "0x"
# for archive eth_call, and PublicNode needs a token, so the probe decides.
add("public:drpc", "https://eth.drpc.org")
add("public:flashbots", "https://rpc.flashbots.net")
add("public:publicnode", "https://ethereum-rpc.publicnode.com")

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
    header = rpc(url, "eth_getBlockByNumber", [block_tag, False])
    if not isinstance(header, dict) or str(header.get("hash", "")).lower() != pinned_hash:
        raise ValueError("pinned header mismatch")
    code = rpc(url, "eth_getCode", [WETH, block_tag])
    if not isinstance(code, str) or not code.startswith("0x") or len(code) < 4:
        raise ValueError("no archive code")
    balance = rpc(url, "eth_call", [{"to": WETH, "data": CALL_DATA}, block_tag])
    if not isinstance(balance, str) or len(balance) != 66 or int(balance, 16) == 0:
        raise ValueError("no archive eth_call state")


chosen = None
for label, url in candidates:
    try:
        probe(url)
    except ValueError as error:
        print("probe failed for " + label + ": " + str(error)[:80])
        continue
    except Exception as error:  # never print a URL or key
        print("probe failed for " + label + ": " + type(error).__name__)
        continue
    print("selected RPC candidate " + label)
    chosen = url
    break

if chosen is None:
    raise SystemExit(
        "FAIL_CLOSED: no archive-capable Mainnet RPC answered at block %d; "
        "set MAINNET_RPC_URL or ALCHEMY_MAINNET_RPC_URL (or ALCHEMY_API_KEY)" % block_number)

env_file = os.environ.get("GITHUB_ENV")
if env_file:
    with open(env_file, "a") as handle:
        for name in ("RPC_URL", "MAINNET_RPC_URL", "FORK_RPC_URL", "MAINNET_FORK_RPC"):
            handle.write("%s=%s\n" % (name, chosen))
        handle.write("EWB_ARCHIVE_RPC_RESOLVED=true\n")
else:
    print(chosen)
PY
