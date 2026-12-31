#!/usr/bin/env python3
"""Verify the committed deed bytecode hashes reproduce from source.

Compiles nothing itself: run after `forge build`. Recomputes sha256 of the
creation and runtime bytecode of the three deed contracts from the current
build and compares with deploy/deed-runtime-hashes.json. Fails closed on any
mismatch. Reads only; signs, deploys and broadcasts nothing.
"""
import hashlib
import json
import pathlib
import subprocess

TARGETS = [
    ("contracts/EWBUnmintedDeedAccount.sol:EWBUnmintedDeedAccount", "EWBUnmintedDeedAccount"),
    ("contracts/EWBMintingRightsAuthority.sol:EWBMintingRightsAuthority", "EWBMintingRightsAuthority"),
    ("contracts/EWBUnmintedRightsVault.sol:EWBUnmintedRightsVault", "EWBUnmintedRightsVault"),
]


def inspect(target, field):
    value = subprocess.check_output(["forge", "inspect", target, field], text=True).strip()
    if not value.startswith("0x"):
        raise SystemExit("forge inspect returned no hex for " + target + " " + field)
    return bytes.fromhex(value[2:])


def main():
    committed = json.loads(pathlib.Path("deploy/deed-runtime-hashes.json").read_text())
    ok = True
    for target, name in TARGETS:
        record = committed["contracts"].get(name)
        if record is None:
            print("MISSING_RECORD " + name)
            ok = False
            continue
        for field, key in (("bytecode", "creation"), ("deployedBytecode", "runtime")):
            data = inspect(target, field)
            digest = hashlib.sha256(data).hexdigest()
            exp_digest = record.get(key + "Sha256")
            exp_bytes = record.get(key + "Bytes")
            if digest != exp_digest or len(data) != exp_bytes:
                print(
                    "MISMATCH %s %s bytes=%d expected=%s sha256=%s expected=%s"
                    % (name, key, len(data), exp_bytes, digest, exp_digest)
                )
                ok = False
            else:
                print("PASS %s %s bytes=%d sha256=%s" % (name, key, len(data), digest))
    if not ok:
        raise SystemExit("FAIL: the current build does not reproduce the committed deed hashes")
    print("PASS: deed bytecode hashes reproduce from source")


if __name__ == "__main__":
    main()
