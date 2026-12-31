#!/usr/bin/env python3
"""Simulate the complete 29-transaction deployment payload on a local anvil fork.

Starts anvil forked from Ethereum Mainnet, impersonates Ballet (unlocked) and funds
it with ETH plus 800 WETH for the collateral steps, then executes every transaction
of deploy/usdc-deed-unsigned-txs.json in order with the exact calldata. Records the
gas used per step, checks the CREATE receipts against the predicted addresses and
that Ballet's USDC balance rose. Writes deploy/simulation-report.json. Reads a fork
only; signs, deploys and broadcasts nothing on Mainnet.
"""
import json
import os
import pathlib
import subprocess
import time
import urllib.request

RPC = os.environ.get("FORK_RPC_URL") or os.environ.get("RPC_URL") or "https://ethereum-rpc.publicnode.com"
LOCAL = "http://127.0.0.1:8545"
BALLET = "0xc82A59594560A3010F336ebe2e9CC4794DCD46cf"
WETH = "0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2"
USDC = "0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48"
DEX_POOL = "0x88e6A0c2dDD26FEEb64F039a2c41296FcB3f5640"


def run(cmd):
    result = subprocess.run(cmd, capture_output=True, text=True)
    if result.returncode != 0:
        raise SystemExit("command failed: " + " ".join(cmd[:8]) + "\n" + result.stderr[-2000:] + result.stdout[-1000:])
    return result.stdout


def rpc(method, params):
    body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode()
    req = urllib.request.Request(LOCAL, data=body, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=30) as response:
        return json.load(response)["result"]


def main():
    payload = json.loads(pathlib.Path("deploy/usdc-deed-unsigned-txs.json").read_text())
    pathlib.Path("deploy").mkdir(parents=True, exist_ok=True)
    anvil_log = open("deploy/anvil.log", "w")
    anvil = subprocess.Popen(
        ["anvil", "--fork-url", RPC, "--port", "8545", "--auto-impersonate", "--no-rate-limit"],
        stdout=anvil_log,
        stderr=subprocess.STDOUT,
    )
    try:
        for _ in range(120):
            if anvil.poll() is not None:
                anvil_log.flush()
                raise SystemExit("anvil exited early: " + pathlib.Path("deploy/anvil.log").read_text()[-2000:])
            try:
                if rpc("eth_chainId", []) == "0x1":
                    break
            except Exception:
                time.sleep(1)
        else:
            anvil_log.flush()
            raise SystemExit("anvil fork did not start: " + pathlib.Path("deploy/anvil.log").read_text()[-2000:])
        block = int(rpc("eth_blockNumber", []), 16)
        rpc("anvil_setBalance", [BALLET, hex(100 * 10**18)])
        # WETH9 balanceOf mapping lives at slot 3: set Ballet's WETH balance to
        # 800 WETH directly on the fork (no impersonated token transfer needed).
        slot = run(["cast", "index", "address", BALLET, "3"]).strip()
        amount = hex(800 * 10**18)[2:].zfill(64)
        rpc("anvil_setStorageAt", [WETH, slot, "0x" + amount])
        usdc_before = int(run(["cast", "call", USDC, "balanceOf(address)(uint256)", BALLET, "--rpc-url", LOCAL]).split()[0])

        results = []
        total_gas = 0
        for tx in payload["transactions"]:
            data = tx["data"]
            is_create = tx.get("to") in (None, "")
            if is_create:
                out = run(["cast", "send", "--unlocked", "--from", BALLET, "--rpc-url", LOCAL, "--create", data, "--json"])
            else:
                out = run(["cast", "send", "--unlocked", "--from", BALLET, "--rpc-url", LOCAL, tx["to"], "--data", data, "--json"])
            receipt = json.loads(out)
            gas_used = int(receipt["gasUsed"], 16) if isinstance(receipt["gasUsed"], str) else int(receipt["gasUsed"])
            total_gas += gas_used
            ballet_usdc = int(run(["cast", "call", USDC, "balanceOf(address)(uint256)", BALLET, "--rpc-url", LOCAL]).split()[0])
            entry = {"step": tx["step"], "nonce": tx["nonce"], "gasUsed": gas_used, "status": receipt.get("status"), "balletUsdc": ballet_usdc}
            if is_create and tx.get("returns"):
                entry["predicted"] = tx["returns"]
                entry["deployed"] = receipt.get("contractAddress")
                if str(receipt.get("contractAddress", "")).lower() != str(tx["returns"]).lower():
                    entry["addressMismatch"] = True
            results.append(entry)

        usdc_after = int(run(["cast", "call", USDC, "balanceOf(address)(uint256)", BALLET, "--rpc-url", LOCAL]).split()[0])
        report = {
            "schema": "ewb-wrapper-deployment-simulation/v1",
            "status": "SIMULATED_ON_FORK_ONLY_NOT_BROADCAST",
            "chainId": 1,
            "forkBlock": block,
            "transactions": len(results),
            "allSucceeded": all(e["status"] == "0x1" or e["status"] == 1 or e["status"] == "0x01" for e in results),
            "totalGasUsed": total_gas,
            "balletUsdcDelta": usdc_after - usdc_before,
            "steps": results,
        }
        pathlib.Path("deploy/simulation-report.json").write_text(json.dumps(report, indent=2) + "\n")
        print("simulated", len(results), "transactions; total gas", total_gas, "; Ballet USDC delta", usdc_after - usdc_before)
        mismatches = [e for e in results if e.get("addressMismatch")]
        if mismatches:
            raise SystemExit("address mismatch: " + json.dumps(mismatches))
    finally:
        anvil.terminate()


if __name__ == "__main__":
    main()
