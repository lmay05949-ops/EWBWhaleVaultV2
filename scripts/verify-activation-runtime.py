"""Authenticated, read-only ERC-6551 implementation runtime certification.

The certificate is SHA-256 of lowercase, 0x-prefixed hexadecimal text,
not Ethereum's keccak256/EXTCODEHASH. No deployment or signing.
"""
import hashlib
import json
import os
import re
import urllib.request

BLOCK = 26727996
HEADER = "0x2f5457d7d2fb81675b33f7af5f0dbc5a3928e217bbf0647210e0534bb825d32c"
CERTIFIED_RUNTIME_SHA256 = "fb7a7b30869efd1d498eac6ee17402930a5fd42d0dd017496fa4e609537909ce"
POLICY = {"PUBLISH_BATCH": "false", "FINANCIAL_STATUS": "HOLD",
          "SIGNING": "DISABLED", "BROADCAST": "DISABLED",
          "LOCK_DURATION_SECONDS": "63072000",
          "FORK_BLOCK_NUMBER": str(BLOCK), "FORK_BLOCK_HASH": HEADER}


def require(condition, message):
    if not condition:
        raise RuntimeError("FAIL_CLOSED: " + message)


def validate_address(address):
    require(isinstance(address, str) and
            re.fullmatch(r"0x[0-9a-fA-F]{40}", address) is not None and
            int(address, 16) != 0, "missing or invalid approved activation implementation")
    return address.lower()


def runtime_digest(code):
    require(isinstance(code, str) and
            re.fullmatch(r"0x(?:[0-9a-fA-F]{2})+", code) is not None,
            "empty or malformed activation runtime")
    return hashlib.sha256(code.lower().encode("ascii")).hexdigest()


def verify(rpc, address):
    """Approval identifies the candidate only; it cannot supply the digest."""
    address = validate_address(address)
    require(rpc("eth_chainId", []) == "0x1", "not Ethereum Mainnet")

    def header():
        result = rpc("eth_getBlockByNumber", [hex(BLOCK), False])
        require(isinstance(result, dict) and result.get("number") == hex(BLOCK)
                and str(result.get("hash", "")).lower() == HEADER,
                "independent pinned header mismatch")

    header()
    for tag in (hex(BLOCK), "latest"):
        code = rpc("eth_getCode", [address, tag])
        require(runtime_digest(code) == CERTIFIED_RUNTIME_SHA256,
                "certified activation runtime SHA-256 mismatch at " + tag)
    header()
    return True


def make_rpc(url):
    require(isinstance(url, str) and url.startswith("https://"),
            "missing authenticated HTTPS RPC")
    def rpc(method, params):
        require(method in ("eth_chainId", "eth_getBlockByNumber", "eth_getCode"),
                "non-read-only RPC method")
        try:
            payload = json.dumps({"jsonrpc": "2.0", "id": 1,
                                  "method": method, "params": params}).encode()
            request = urllib.request.Request(url, data=payload,
                        headers={"Content-Type": "application/json"})
            with urllib.request.urlopen(request, timeout=30) as response:
                result = json.load(response)
            if (not isinstance(result, dict) or result.get("id") != 1 or
                    result.get("error") or result.get("result") is None):
                raise ValueError()
            return result["result"]
        except Exception:
            raise RuntimeError("FAIL_CLOSED: authenticated RPC read failed: " + method) from None
    return rpc


def main():
    for key, expected in POLICY.items():
        require(os.environ.get(key) == expected, "review policy mismatch: " + key)
    candidate = validate_address(os.environ.get("APPROVED_ACTIVATION_IMPLEMENTATION"))
    verify(make_rpc(os.environ.get("MAINNET_FORK_RPC")), candidate)
    print("PASS: independently certified deployed activation runtime at pinned and latest block; financial HOLD")


if __name__ == "__main__":
    main()
