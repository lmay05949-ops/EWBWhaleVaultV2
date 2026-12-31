#!/usr/bin/env python3
"""Fill the executable creation calldata into the deed-only unsigned txs.

Reads deploy/creation-bytecode/*.hex, verifies each sha256 against
deploy/deed-runtime-hashes.json, and writes the full `data` of steps 1-3
(creation bytecode plus ABI-encoded constructor arguments). Steps 4-15 keep
their committed calldata. Reads and writes the JSON only; signs, deploys and
broadcasts nothing.
"""
import hashlib
import json
import pathlib


def creation(name, hashes):
    raw = "".join(pathlib.Path("deploy/creation-bytecode", name + ".hex").read_text().split())
    if not raw.startswith("0x"):
        raise SystemExit("not 0x hex: " + name)
    data = bytes.fromhex(raw[2:])
    digest = hashlib.sha256(data).hexdigest()
    expected = hashes["contracts"][name]["creationSha256"]
    if digest != expected:
        raise SystemExit("creation hash mismatch for " + name + ": " + digest)
    return raw


def word_address(address):
    a = address.strip().lower()
    if a.startswith("0x"):
        a = a[2:]
    if len(a) != 40 or any(c not in "0123456789abcdef" for c in a):
        raise SystemExit("bad address: " + address)
    return "0" * 24 + a


def main():
    hashes = json.loads(pathlib.Path("deploy/deed-runtime-hashes.json").read_text())
    path = pathlib.Path("deploy/deed-only-unsigned-txs.json")
    txs = json.loads(path.read_text())

    account_hex = creation("EWBUnmintedDeedAccount", hashes)
    vault_hex = creation("EWBUnmintedRightsVault", hashes)
    authority_hex = creation("EWBMintingRightsAuthority", hashes)

    by_step = {t["step"]: t for t in txs["transactions"]}
    by_step[1]["data"] = account_hex
    by_step[2]["data"] = vault_hex + word_address(by_step[2]["args"][0])
    impl, vault_addr = by_step[3]["args"]
    by_step[3]["data"] = authority_hex + word_address(impl) + word_address(vault_addr)

    path.write_text(json.dumps(txs, indent=2) + "\n")
    print("filled creation calldata for steps 1-3; hashes verified")


if __name__ == "__main__":
    main()
