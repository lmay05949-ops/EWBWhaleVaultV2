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


def immutable_ranges(target):
    """Fresh constructor-immutable byte ranges from the compiled artifact.

    Printed on a mismatch so the recorded ranges can be corrected from the run
    that found them; nothing is written here.
    """
    contract = target.split(":")[1]
    source = target.split(":")[0].split("/")[-1]
    path = pathlib.Path("out") / source / (contract + ".json")
    if not path.exists():
        return []
    artifact = json.loads(path.read_text())
    refs = artifact.get("deployedBytecode", {}).get("immutableReferences")
    if refs is None:
        refs = artifact.get("immutableReferences", {})
    ranges = []
    if isinstance(refs, dict):
        for entries in refs.values():
            for entry in entries or []:
                ranges.append([int(entry["start"]), int(entry["length"])])
    ranges.sort()
    return ranges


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
                if key == "runtime":
                    print("FRESH %s %s" % (name, json.dumps({
                        "creationBytes": len(inspect(target, "bytecode")),
                        "creationSha256": hashlib.sha256(inspect(target, "bytecode")).hexdigest(),
                        "runtimeBytes": len(data),
                        "runtimeSha256": digest,
                        "immutableReferences": immutable_ranges(target),
                    }, sort_keys=True)))
            else:
                print("PASS %s %s bytes=%d sha256=%s" % (name, key, len(data), digest))
    if not ok:
        raise SystemExit("FAIL: the current build does not reproduce the committed deed hashes")
    print("PASS: deed bytecode hashes reproduce from source")


if __name__ == "__main__":
    main()
