#!/usr/bin/env python3
"""Build the unsigned deed-attachment transaction JSON from a local Foundry fork.

Reads broadcast/AttachDeedToMintingRights.s.sol/1/run-latest.json produced by a
local anvil fork (no Mainnet transaction, no private key) and writes the
unsigned transaction list for external Ballet signing. Nothing is signed or
broadcast to Mainnet.
"""
import json
import os
import pathlib
import sys


def to_int(value):
    if isinstance(value, int):
        return value
    if isinstance(value, str):
        return int(value, 16) if value.startswith("0x") else int(value)
    return int(value or 0)


def main():
    src = pathlib.Path(sys.argv[1])
    dst = pathlib.Path(sys.argv[2])
    record = json.loads(src.read_text())
    txs = record.get("transactions", [])
    start_nonce = int(os.environ["START_NONCE"])
    admin = os.environ["ADMIN"].lower()
    out_txs = []
    created = {}
    for i, entry in enumerate(txs):
        kind = entry.get("transactionType", "CALL")
        tx = entry.get("transaction", {}) or {}
        nonce = tx.get("nonce")
        nonce = start_nonce + i if nonce is None else to_int(nonce)
        to = None if kind == "CREATE" else (tx.get("to") or entry.get("contractAddress"))
        value = tx.get("value", "0x0")
        value = str(to_int(value))
        data = tx.get("input") or tx.get("data") or "0x"
        item = {
            "step": i + 1,
            "nonce": nonce,
            "from": admin,
            "to": to,
            "value": value,
            "kind": kind,
            "call": entry.get("function") or entry.get("contractName") or kind,
            "data": data,
        }
        if entry.get("arguments") is not None:
            item["arguments"] = entry.get("arguments")
        if kind == "CREATE":
            predicted = entry.get("contractAddress")
            item["predictedContract"] = predicted
            if entry.get("contractName") and predicted:
                created[entry["contractName"]] = predicted
        out_txs.append(item)

    out = {
        "schema": "ewb-deed-attachment-unsigned-txs/v1",
        "status": "UNSIGNED_PREPARED_ON_LOCAL_FORK",
        "financialStatus": "HOLD",
        "signing": "EXTERNAL_BALLET_ONLY",
        "broadcastEnabled": False,
        "chainId": 1,
        "from": admin,
        "startNonce": start_nonce,
        "nonceWarning": "Re-read the administrator pending nonce before signing; the nonces and every CREATE address depend on startNonce.",
        "noMainnetTransactionSent": True,
        "oracle": {
            "name": "EWBFloorOracleFresh",
            "contract": created.get("EWBFloorOracleFresh") or os.environ.get("ORACLE", ""),
            "tier0FloorWei": "315000000000000000000",
            "tier1FloorWei": "22000000000000000000",
            "chainlinkEthUsdFeed": "0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419",
            "note": "EPIC tier valuation and market floor stay distinct; Oracle V1 is left unchanged",
        },
        "predicted": {
            "implementation": os.environ.get("IMPL", ""),
            "vault": os.environ.get("VAULT", ""),
            "authority": os.environ.get("AUTHORITY", ""),
            "bridge": os.environ.get("BRIDGE", ""),
            "account761": os.environ.get("ACC761", ""),
            "account871": os.environ.get("ACC871", ""),
        },
        "bridge": {
            "contract": os.environ.get("BRIDGE", ""),
            "vault": os.environ.get("VAULT", ""),
            "oracle": os.environ.get("ORACLE", ""),
            "deedAuthority": os.environ.get("AUTHORITY", ""),
            "usdc": "0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48",
            "ltvBps": 3000,
            "maxPerLockUsdc": "10000000000",
            "termSeconds": 63072000,
            "fundingAddress": None,
            "note": "Asset bridge deployed between the deed (vault/authority) and the ERC-6551 accounts. fundingAddress is unset until a lender is named and must be set before any finance() call.",
        },
        "verifyAfterSigning": {
            "deedController": admin,
            "settlementBeneficiary": admin,
            "deedRights": [761, 871],
            "combinedDeedValueWei": "630000000000000000000",
            "authorityOracleFloorWei": "315000000000000000000",
            "bothAccountsOracleFloorWei": "315000000000000000000",
            "bridge": os.environ.get("BRIDGE", ""),
            "bridgeDeedAuthority": os.environ.get("AUTHORITY", ""),
            "bridgeFundingAddress": None,
            "note": "Both bound accounts consume the authority oracle valuation (315 ETH) through status(). The bridge verifies the lock against the fresh 315 ETH tier floor through the vault.",
        },
        "transactions": out_txs,
    }
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(json.dumps(out, indent=2) + "\n")
    print("wrote %d unsigned transactions to %s" % (len(out_txs), dst))


if __name__ == "__main__":
    main()
