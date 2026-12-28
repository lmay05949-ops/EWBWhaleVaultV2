"""Authenticated, read-only ERC-6551 drawdown delegatee verification.

Verifies the proposed delegatee against its deployed Mainnet runtime at the
pinned and latest block, its required ABI selectors, its access-control
configuration and the Aave credit delegation from the funded account.

No deployment, signing, transaction preparation or broadcast.
"""
import hashlib
import json
import os
import re
import urllib.request

BLOCK = 26727996
HEADER = "0x2f5457d7d2fb81675b33f7af5f0dbc5a3928e217bbf0647210e0534bb825d32c"
POLICY = {
    "PUBLISH_BATCH": "false",
    "FINANCIAL_STATUS": "HOLD",
    "SIGNING": "DISABLED",
    "BROADCAST": "DISABLED",
    "LOCK_DURATION_SECONDS": "63072000",
    "FORK_BLOCK_NUMBER": str(BLOCK),
    "FORK_BLOCK_HASH": HEADER,
}

BALLET = "0xc82a59594560a3010f336ebe2e9cc4794dcd46cf"
POOL = "0x87870bca3f3fd6335c3f4ce8392d69350b4fa4e2"
USDC = "0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48"
USDC_DEBT = "0x72e95b8931767c79ba4eee721354d6e99a61d004"
MAX_AGGREGATE_OUTSTANDING_USDC = 20_000_000_000
REQUIRED_DELEGATION_USDC = 20_000_000_000

SELECTORS = {
    "owner": "8da5cb5b",
    "recipient": "66d003ac",
    "POOL": "7535d246",
    "USDC": "89a30271",
    "USDC_DEBT": "43a70d01",
    "borrowCap": "44d9dca6",
    "totalOutstanding": "16078d04",
    "borrowAllowance": "6bd76d24",
}


def require(condition, message):
    if not condition:
        raise RuntimeError("FAIL_CLOSED: " + message)


def validate_address(address, name):
    require(
        isinstance(address, str)
        and re.fullmatch(r"0x[0-9a-fA-F]{40}", address) is not None
        and int(address, 16) != 0,
        "missing or invalid " + name,
    )
    return address.lower()


def runtime_digest(code):
    require(
        isinstance(code, str)
        and re.fullmatch(r"0x(?:[0-9a-fA-F]{2})+", code) is not None,
        "empty or malformed delegatee runtime",
    )
    return hashlib.sha256(code.lower().encode("ascii")).hexdigest()


def word(value, name):
    require(
        isinstance(value, str) and re.fullmatch(r"0x[0-9a-fA-F]{64}", value) is not None,
        "missing or reverted delegatee getter: " + name,
    )
    return int(value, 16)


def address_word(value, name):
    return "0x%040x" % word(value, name)


def abi_word(value):
    return "%064x" % value


def abi_address(value):
    return value.lower().replace("0x", "").rjust(64, "0")


def call_data(selector, args=()):
    return "0x" + selector + "".join(args)


def verify(rpc, delegatee, delegator, approved_runtime_sha256):
    """Returns evidence only when every runtime, ABI, access and delegation check passes."""
    delegatee = validate_address(delegatee, "proposed delegatee")
    delegator = validate_address(delegator, "funded delegator")
    require(delegator != BALLET, "delegator must be the settlement account, not Ballet")
    require(
        delegatee not in (BALLET, delegator, POOL, USDC, USDC_DEBT),
        "delegatee overlaps a fixed route address",
    )
    require(
        isinstance(approved_runtime_sha256, str)
        and re.fullmatch(r"[0-9a-fA-F]{64}", approved_runtime_sha256) is not None,
        "missing or invalid approved delegatee runtime SHA-256",
    )
    approved_runtime_sha256 = approved_runtime_sha256.lower()

    require(rpc("eth_chainId", []) == "0x1", "not Ethereum Mainnet")

    def header():
        result = rpc("eth_getBlockByNumber", [hex(BLOCK), False])
        require(
            isinstance(result, dict)
            and result.get("number") == hex(BLOCK)
            and str(result.get("hash", "")).lower() == HEADER,
            "independent pinned header mismatch",
        )

    header()
    runtimes = {}
    for tag in (hex(BLOCK), "latest"):
        code = rpc("eth_getCode", [delegatee, tag])
        digest = runtime_digest(code)
        require(digest == approved_runtime_sha256, "delegatee runtime SHA-256 mismatch at " + tag)
        runtimes[tag] = {"bytes": (len(code) - 2) // 2, "sha256": digest}
    require(
        runtimes[hex(BLOCK)]["sha256"] == runtimes["latest"]["sha256"],
        "delegatee runtime changed between pinned and latest block",
    )
    header()

    errors = []

    def read_word(name, to=delegatee, selector=None, args=()):
        data = call_data(selector or SELECTORS[name], args)
        try:
            result = rpc("eth_call", [{"to": to, "data": data}, hex(BLOCK)])
            return word(result, name)
        except RuntimeError as exc:
            errors.append(str(exc))
            return None

    owner = read_word("owner")
    recipient = read_word("recipient")
    pool = read_word("POOL")
    usdc = read_word("USDC")
    debt = read_word("USDC_DEBT")
    borrow_cap = read_word("borrowCap")
    total_outstanding = read_word("totalOutstanding")
    allowance = read_word(
        "borrowAllowance",
        to=USDC_DEBT,
        args=(abi_address(delegator), abi_address(delegatee)),
    )
    header()

    if owner is not None and "0x%040x" % owner != BALLET:
        errors.append("delegatee owner is not Ballet")
    if recipient is not None and "0x%040x" % recipient != BALLET:
        errors.append("delegatee recipient is not Ballet")
    if pool is not None and "0x%040x" % pool != POOL:
        errors.append("delegatee POOL mismatch")
    if usdc is not None and "0x%040x" % usdc != USDC:
        errors.append("delegatee USDC mismatch")
    if debt is not None and "0x%040x" % debt != USDC_DEBT:
        errors.append("delegatee USDC_DEBT mismatch")
    if borrow_cap is not None:
        if borrow_cap > MAX_AGGREGATE_OUTSTANDING_USDC:
            errors.append("delegatee borrowCap exceeds the 20,000 USDC maximum")
        if borrow_cap < REQUIRED_DELEGATION_USDC:
            errors.append("delegatee borrowCap is below the 20,000 USDC draw")
    if total_outstanding is not None:
        if total_outstanding > MAX_AGGREGATE_OUTSTANDING_USDC:
            errors.append("delegatee totalOutstanding exceeds the 20,000 USDC maximum")
        if borrow_cap is not None and borrow_cap - total_outstanding < REQUIRED_DELEGATION_USDC:
            errors.append("delegatee cannot accommodate a 20,000 USDC aggregate draw")
    if allowance is not None and allowance < REQUIRED_DELEGATION_USDC:
        errors.append("Aave borrowAllowance from the settlement account is below 20,000 USDC")

    if errors:
        raise RuntimeError("FAIL_CLOSED: delegatee verification failed: " + "; ".join(errors))

    return {
        "delegatee": delegatee,
        "delegator": delegator,
        "block": BLOCK,
        "runtime": runtimes,
        "owner": "0x%040x" % owner,
        "recipient": "0x%040x" % recipient,
        "pool": "0x%040x" % pool,
        "usdc": "0x%040x" % usdc,
        "usdcDebt": "0x%040x" % debt,
        "borrowCap": str(borrow_cap),
        "totalOutstanding": str(total_outstanding),
        "maxAggregateOutstandingUsdc": str(MAX_AGGREGATE_OUTSTANDING_USDC),
        "borrowAllowance": str(allowance),
    }


def make_rpc(url):
    require(isinstance(url, str) and url.startswith("https://"), "missing authenticated HTTPS RPC")

    def rpc(method, params):
        require(
            method in ("eth_chainId", "eth_getBlockByNumber", "eth_getCode", "eth_call"),
            "non-read-only RPC method",
        )
        try:
            payload = json.dumps(
                {"jsonrpc": "2.0", "id": 1, "method": method, "params": params}
            ).encode()
            request = urllib.request.Request(
                url, data=payload, headers={"Content-Type": "application/json"}
            )
            with urllib.request.urlopen(request, timeout=30) as response:
                result = json.load(response)
            if not isinstance(result, dict) or result.get("id") != 1:
                raise ValueError()
            error = result.get("error")
            if method == "eth_call" and isinstance(error, dict) and error.get("code") == 3:
                # A missing selector reverts; verify() reports it as an ABI failure.
                return None
            if error or result.get("result") is None:
                raise ValueError()
            return result["result"]
        except RuntimeError:
            raise
        except Exception:
            raise RuntimeError("FAIL_CLOSED: authenticated RPC read failed: " + method) from None

    return rpc


def main():
    for key, expected in POLICY.items():
        require(os.environ.get(key) == expected, "review policy mismatch: " + key)
    delegatee = validate_address(os.environ.get("LIVE_DELEGATEE"), "proposed delegatee")
    delegator = validate_address(os.environ.get("LIVE_DELEGATOR"), "funded delegator")
    approved = os.environ.get("LIVE_DELEGATEE_RUNTIME_SHA256", "")
    evidence = verify(
        make_rpc(os.environ.get("MAINNET_FORK_RPC")),
        delegatee,
        delegator,
        approved,
    )
    print(json.dumps(evidence, indent=2))
    print("PASS: delegatee runtime, ABI, access controls and Aave delegation verified; financial HOLD")


if __name__ == "__main__":
    main()
