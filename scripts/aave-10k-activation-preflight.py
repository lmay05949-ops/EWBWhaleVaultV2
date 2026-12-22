#!/usr/bin/env python3
"""Read-only Ethereum Mainnet Aave V3 / EWB activation gate.

Requires Python 3, Foundry cast (selector hashing only), and MAINNET_RPC_URL.
No private key, signature, transaction, or fork funding. Exit 2 on HOLD;
exit 0 means *read gates* passed, NOT approval to borrow. No calldata emitted.
"""
import json
import os
import re
import subprocess
import sys
import urllib.request

POOL = "0x87870bca3f3fd6335c3f4ce8392d69350b4fa4e2"
USDC = "0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48"
DEBT = "0x72e95b8931767c79ba4eee721354d6e99a61d004"
OWNER = "0xc82a59594560a3010f336ebe2e9cc4794dcd46cf"
NFT = "0x0c06d6a17eb208a9bc7bd698eb6f22379209e3a4"
DRAW = 10_000 * 10**6
MIN_HF = 15 * 10**17

def address(value):
    if not re.fullmatch(r"0x[0-9a-fA-F]{40}", value or "") or int(value, 16) == 0:
        raise ValueError("Missing/invalid nonzero Ethereum address")
    return value.lower()

def word(value):
    return int(value, 16).to_bytes(32, "big").hex() if isinstance(value, str) else value.to_bytes(32, "big").hex()

def rpc(method, params):
    request = urllib.request.Request(os.environ["MAINNET_RPC_URL"],
        data=json.dumps({"jsonrpc":"2.0","id":1,"method":method,"params":params}).encode(),
        headers={"Content-Type":"application/json"})
    with urllib.request.urlopen(request, timeout=20) as response:
        result = json.load(response)
    if "error" in result or "result" not in result:
        raise RuntimeError("RPC read failed: " + method)
    return result["result"]

def call(target, signature, *args):
    selector = subprocess.check_output(["cast", "sig", signature], text=True).strip()
    result = rpc("eth_call", [{"to":target,"data":selector+"".join(map(word,args))}, BLOCK])
    raw = bytes.fromhex(result[2:])
    if not raw or len(raw) % 32:
        raise RuntimeError("Unexpected ABI response: " + signature)
    return [int.from_bytes(raw[i:i+32], "big") for i in range(0,len(raw),32)]

def addr_word(value):
    if value >> 160:
        raise ValueError("Invalid address ABI word")
    return address("0x"+format(value,"040x"))

def one(target, signature, *args):
    values = call(target, signature, *args)
    if len(values) != 1:
        raise RuntimeError("Unexpected scalar response: " + signature)
    return values[0]

def projected_hf(collateral, threshold_bps, debt, extra_debt):
    if debt + extra_debt <= 0:
        raise ValueError("Projected debt must be positive")
    return collateral * threshold_bps * 10**18 // (10_000 * (debt + extra_debt))

def main():
    global BLOCK
    if int(rpc("eth_chainId", []),16) != 1:
        raise ValueError("Wrong chain; Ethereum Mainnet required")
    BLOCK = rpc("eth_blockNumber", [])
    block = rpc("eth_getBlockByNumber", [BLOCK, False])
    print("Pinned Mainnet block:", int(BLOCK,16))
    # Require actual deployed addresses. Never substitute a predicted address.
    delegatee = address(os.getenv("EWB_DELEGATEE"))
    lock = address(os.getenv("EWB_DEBT_LOCK"))
    token = int(os.environ["EWB_TOKEN_ID"])
    if token not in {4283,5919,6037,6234}:
        raise ValueError("Only recorded candidate IDs allowed; 636 and 640 excluded")
    for target in (POOL,USDC,DEBT,NFT,delegatee,lock):
        if rpc("eth_getCode",[target,BLOCK]) in ("0x","0x0"):
            raise ValueError("No deployed bytecode: " + target)
    if addr_word(one(NFT,"ownerOf(uint256)",token)) != OWNER:
        raise ValueError("NFT owner mismatch")
    if addr_word(one(lock,"owner()")) != OWNER:
        raise ValueError("Lock owner mismatch")
    account = addr_word(one(lock,"accountOf(uint256)",token))
    if rpc("eth_getCode",[account,BLOCK]) in ("0x","0x0"):
        raise ValueError("Account not deployed")
    cid, collection, token_id = call(account,"token()")
    if cid != 1 or addr_word(collection) != NFT or token_id != token:
        raise ValueError("ERC-6551 binding mismatch")
    if one(lock,"locked(address)",account) != 1:
        raise ValueError("Account not locked")
    expiry = one(lock,"expiresAt(address)",account)
    if expiry <= int(block["timestamp"],16):
        raise ValueError("Lock expired")
    if addr_word(one(delegatee,"owner()")) != OWNER or addr_word(one(delegatee,"recipient()")) != OWNER:
        raise ValueError("Delegatee owner/recipient mismatch")
    if addr_word(one(delegatee,"debtLock()")) != lock or addr_word(one(delegatee,"account()")) != account:
        raise ValueError("Atomic delegatee lock/account mismatch")
    if one(delegatee,"tokenId()") != token or one(delegatee,"drawn()") != 0:
        raise ValueError("Token mismatch or lifetime draw already used")
    if addr_word(one(account,"policy()")) != lock:
        raise ValueError("Account policy mismatch")
    for getter, expected in (("POOL()",POOL),("USDC()",USDC),("USDC_DEBT()",DEBT)):
        if addr_word(one(delegatee,getter)) != expected:
            raise ValueError("Delegatee configuration mismatch: "+getter)
    if addr_word(one(DEBT,"UNDERLYING_ASSET_ADDRESS()")) != USDC:
        raise ValueError("Variable debt token asset mismatch")
    if addr_word(one(DEBT,"POOL()")) != POOL:
        raise ValueError("Variable debt token Pool mismatch")
    if one(lock,"debtOf(address)",account) != 0 or one(DEBT,"balanceOf(address)",account) != 0:
        raise ValueError("Existing USDC debt; fresh debt-only route refused")
    data = call(POOL,"getUserAccountData(address)",account)
    collateral, debt, available, threshold, ltv, health = data
    allowance = one(DEBT,"borrowAllowance(address,address)",account,delegatee)
    provider = addr_word(one(POOL,"ADDRESSES_PROVIDER()"))
    oracle = addr_word(one(provider,"getPriceOracle()"))
    price = one(oracle,"getAssetPrice(address)",USDC)
    if price == 0 or one(USDC,"decimals()") != 6:
        raise ValueError("USDC price/decimals unavailable")
    extra = (DRAW*price + 10**6 - 1)//10**6
    hf_after = projected_hf(collateral,threshold,debt,extra)
    cap = one(delegatee,"borrowCap()")
    outstanding = one(delegatee,"totalOutstanding()")
    config = one(POOL,"getConfiguration(address)",USDC)
    reserve_ok = bool(config & (1<<56)) and not bool(config & ((1<<57)|(1<<60))) and bool(config & (1<<58))
    checks = {
        "positive_collateral": collateral > 0,
        "no_existing_Aave_debt": debt == 0,
        "available_borrow_value": available >= extra,
        "USDC_delegation": allowance >= DRAW,
        "health_after_at_least_1_5": hf_after >= MIN_HF,
        "health_before_at_least_1_5": health >= MIN_HF,
        "delegatee_cap": outstanding == 0 and cap == DRAW,
        "zero_forwarding_reserve": one(delegatee,"repaymentReserve()") == 0,
        "reserve_active_borrowable_not_paused_or_frozen": reserve_ok,
    }
    print(json.dumps({"account":account,"collateral_base":collateral,"debt_base":debt,
         "available_borrow_base":available,"usdc_delegation_base":allowance,
         "projected_health_factor_1e18":hf_after,"checks":checks},indent=2))
    if not all(checks.values()):
        raise ValueError("One or more funding gates failed")
    print("READ GATES PASS; HOLD until verified runtime, lien/deed acceptance, final fork simulation and independent review of the atomic implementation are confirmed.")
    return 0

if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        # Do not include RPC URL or credentials in output.
        print("HOLD:", str(exc) if isinstance(exc, ValueError) else type(exc).__name__, file=sys.stderr)
        sys.exit(2)
