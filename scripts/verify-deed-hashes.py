#!/usr/bin/env python3
"""Independent byte-for-byte check of the deed contract bytecode files.

Recomputes sha256 from the committed hex files (deploy/creation-bytecode and
deploy/runtime-bytecode) and compares the result with
deploy/deed-runtime-hashes.json and the expected hashes in
deploy/deed-only-deployment-manifest.json. Fails closed on any mismatch,
missing file or manifest hash. Reads only; signs and sends nothing.
"""
import hashlib
import json
import pathlib
import sys

REQUIRED = ("EWBUnmintedDeedAccount", "EWBMintingRightsAuthority", "EWBUnmintedRightsVault")
KINDS = (("creation", "deploy/creation-bytecode"), ("runtime", "deploy/runtime-bytecode"))


def load_bytes(path):
    raw = "".join(path.read_text().split())
    if not raw.startswith("0x"):
        raise ValueError("not 0x hex: " + str(path))
    return bytes.fromhex(raw[2:])


def main():
    hashes = json.loads(pathlib.Path("deploy/deed-runtime-hashes.json").read_text())
    manifest = json.loads(pathlib.Path("deploy/deed-only-deployment-manifest.json").read_text())
    manifest_by_name = {c["name"]: c for c in manifest.get("contracts", [])}
    ok = True
    for name in REQUIRED:
        record = hashes["contracts"].get(name)
        if record is None:
            print("MISSING_RECORD " + name)
            ok = False
            continue
        for kind, directory in KINDS:
            path = pathlib.Path(directory) / (name + ".hex")
            if not path.exists():
                print("MISSING_FILE " + str(path))
                ok = False
                continue
            data = load_bytes(path)
            digest = hashlib.sha256(data).hexdigest()
            expected_digest = record.get(kind + "Sha256")
            expected_size = record.get(kind + "Bytes")
            if digest != expected_digest or len(data) != expected_size:
                print(
                    "MISMATCH %s %s bytes=%d expected=%s sha256=%s expected=%s"
                    % (name, kind, len(data), expected_size, digest, expected_digest)
                )
                ok = False
            else:
                print("PASS %s %s bytes=%d sha256=%s" % (name, kind, len(data), digest))
        entry = manifest_by_name.get(name)
        if entry is None:
            print("MANIFEST_MISSING_ENTRY " + name)
            ok = False
            continue
        for kind, _ in KINDS:
            expected = entry.get(kind + "Sha256")
            actual = record.get(kind + "Sha256")
            if expected != actual:
                print("MANIFEST_MISMATCH %s %s manifest=%s recorded=%s" % (name, kind, expected, actual))
                ok = False
    if not ok:
        print("FAIL: the committed bytecode, recorded hashes and manifest disagree")
        sys.exit(1)
    print("PASS: committed bytecode files, recorded hashes and manifest agree")


if __name__ == "__main__":
    main()
