#!/usr/bin/env python3
"""Compile the packaged deed-credit handshake contracts in an isolated project.

The sources under deed-credit-handshake/contracts are not part of the main
Foundry build (src = contracts). Their committed verification hex predates the
last source change (facility cap retired to 20,000 USDC and the oracle
requirement added), so this script compiles them afresh with the settings the
package records (solc 0.8.19, optimizer 200 runs, viaIR, Paris) and writes
creation and runtime-template bytecode for the unsigned payloads. Reads source
only; signs, deploys and broadcasts nothing.
"""
import hashlib
import json
import pathlib
import shutil
import subprocess
import tempfile

TARGETS = [
    ("EWBDeedCreditHandshakeUsdc", "contracts/EWBDeedCreditHandshake.sol", "EWBDeedCreditHandshake"),
    ("EWBRouteOneFundingWrapper", "contracts/EWBRouteOneFundingWrapper.sol", "EWBRouteOneFundingWrapper"),
]
# Compiled by the main project (src = contracts); forge build has already run.
ROOT_TARGETS = [
    ("EWBHandshakeWeth", "contracts/EWBDeedCreditHandshake.sol", "EWBDeedCreditHandshake"),
]


def wrap_hex(data: bytes) -> str:
    text = "0x" + data.hex()
    return "\n".join(text[i : i + 120] for i in range(0, len(text), 120)) + "\n"


def inspect(project: pathlib.Path, target: str, field: str) -> bytes:
    value = subprocess.check_output(["forge", "inspect", target, field], cwd=project, text=True).strip()
    if not value.startswith("0x"):
        raise SystemExit("forge inspect returned no hex for " + target + " " + field)
    return bytes.fromhex(value[2:])


def main() -> None:
    root = pathlib.Path.cwd()
    src = root / "deed-credit-handshake" / "contracts"
    creation_dir = root / "deploy" / "creation-bytecode"
    runtime_dir = root / "deploy" / "runtime-bytecode"
    creation_dir.mkdir(parents=True, exist_ok=True)
    runtime_dir.mkdir(parents=True, exist_ok=True)
    artifacts = {}
    with tempfile.TemporaryDirectory() as tmp:
        project = pathlib.Path(tmp) / "handshake"
        (project / "contracts").mkdir(parents=True)
        for path in sorted(src.glob("*.sol")):
            shutil.copy(path, project / "contracts" / path.name)
        (project / "foundry.toml").write_text(
            "[profile.default]\n"
            'src = "contracts"\n'
            'out = "out"\n'
            "libs = []\n"
            'solc_version = "0.8.19"\n'
            "optimizer = true\n"
            "optimizer_runs = 200\n"
            "via_ir = true\n"
            'evm_version = "paris"\n'
        )
        subprocess.run(["forge", "build"], cwd=project, check=True)
        for name, source, contract in TARGETS:
            creation = inspect(project, source + ":" + contract, "bytecode")
            runtime = inspect(project, source + ":" + contract, "deployedBytecode")
            (creation_dir / (name + ".hex")).write_text(wrap_hex(creation))
            (runtime_dir / (name + ".hex")).write_text(wrap_hex(runtime))
            artifacts[name] = {
                "source": "deed-credit-handshake/" + source + ":" + contract,
                "creationBytes": len(creation),
                "creationSha256": hashlib.sha256(creation).hexdigest(),
                "runtimeTemplateBytes": len(runtime),
                "runtimeTemplateSha256": hashlib.sha256(runtime).hexdigest(),
            }
            print(name + " creation bytes=" + str(len(creation)) + " runtime bytes=" + str(len(runtime)))
    for name, source, contract in ROOT_TARGETS:
        creation = inspect(root, source + ":" + contract, "bytecode")
        runtime = inspect(root, source + ":" + contract, "deployedBytecode")
        (creation_dir / (name + ".hex")).write_text(wrap_hex(creation))
        (runtime_dir / (name + ".hex")).write_text(wrap_hex(runtime))
        artifacts[name] = {
            "source": source + ":" + contract,
            "creationBytes": len(creation),
            "creationSha256": hashlib.sha256(creation).hexdigest(),
            "runtimeTemplateBytes": len(runtime),
            "runtimeTemplateSha256": hashlib.sha256(runtime).hexdigest(),
        }
        print(name + " creation bytes=" + str(len(creation)) + " runtime bytes=" + str(len(runtime)))
    record = {
        "schema": "ewb-handshake-artifacts/v1",
        "compiler": {
            "solc": "0.8.19",
            "optimizer": True,
            "optimizerRuns": 200,
            "viaIr": True,
            "evmVersion": "paris",
        },
        "note": (
            "Compiled from the current deed-credit-handshake/contracts sources in an isolated Foundry "
            "project; supersedes the older hex committed in deed-credit-handshake/verification/."
        ),
        "artifacts": artifacts,
    }
    (root / "deploy" / "handshake-artifacts.json").write_text(json.dumps(record, indent=2) + "\n")
    print(json.dumps(record, indent=2))


if __name__ == "__main__":
    main()
