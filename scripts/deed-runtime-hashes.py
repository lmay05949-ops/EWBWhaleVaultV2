#!/usr/bin/env python3
"""Record runtime and creation bytecode hashes of the deed contracts.

Builds nothing itself: run after `forge build`. Writes
deploy/deed-runtime-hashes.json with the sha256 of the runtime and creation
bytecode for the three deed contracts, so the manifest can cite exact expected
hashes. Reads only; signs, deploys and broadcasts nothing.
"""
import hashlib
import json
import pathlib
import subprocess

TARGETS = [
    ("contracts/EWBUnmintedDeedAccount.sol:EWBUnmintedDeedAccount", "EWBUnmintedDeedAccount"),
    ("contracts/EWBMintingRightsAuthority.sol:EWBMintingRightsAuthority", "EWBMintingRightsAuthority"),
    ("contracts/EWBUnmintedRightsVault.sol:EWBUnmintedRightsVault", "EWBUnmintedRightsVault"),
    ("contracts/EWBTwoRightDeedBinding.sol:EWBTwoRightDeedBinding", "EWBTwoRightDeedBinding"),
]


def inspect(target, field):
    value = subprocess.check_output(["forge", "inspect", target, field], text=True).strip()
    if not value.startswith("0x"):
        raise SystemExit("forge inspect returned no hex for " + target + " " + field)
    return bytes.fromhex(value[2:])


def main():
    out = {
        "solc": "0.8.19",
        "optimizerRuns": 200,
        "evmVersion": "cancun",
        "viaIr": False,
        "financialStatus": "HOLD",
        "contracts": {},
    }
    for target, name in TARGETS:
        creation = inspect(target, "bytecode")
        runtime = inspect(target, "deployedBytecode")
        out["contracts"][name] = {
            "source": target.split(":")[0].split("/")[-1],
            "creationBytes": len(creation),
            "creationSha256": hashlib.sha256(creation).hexdigest(),
            "runtimeBytes": len(runtime),
            "runtimeSha256": hashlib.sha256(runtime).hexdigest(),
        }
    path = pathlib.Path("deploy/deed-runtime-hashes.json")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(out, indent=2) + "\n")
    print(path.read_text())

    # Creation bytecode of the three deployment contracts, verbatim, for
    # verification and transaction building. Never a hash in its place.
    bytecode_dir = pathlib.Path("deploy/creation-bytecode")
    bytecode_dir.mkdir(parents=True, exist_ok=True)
    runtime_dir = pathlib.Path("deploy/runtime-bytecode")
    runtime_dir.mkdir(parents=True, exist_ok=True)
    for target, name in TARGETS[:3]:
        creation = inspect(target, "bytecode")
        runtime = inspect(target, "deployedBytecode")
        for directory, data in ((bytecode_dir, creation), (runtime_dir, runtime)):
            text = "0x" + data.hex()
            # Wrapped at 120 characters per line so every line stays readable by
            # tools that cut long lines; join the lines for the verbatim 0x string.
            lines = [text[i:i + 120] for i in range(0, len(text), 120)]
            (directory / (name + ".hex")).write_text("\n".join(lines) + "\n")
        print(name + " creation bytes: " + str(len(creation)) + ", runtime bytes: " + str(len(runtime)))


if __name__ == "__main__":
    main()
