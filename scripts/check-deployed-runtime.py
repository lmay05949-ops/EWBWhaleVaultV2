#!/usr/bin/env python3
"""Check a deployed runtime against the compiled artifact and expected template hash.

Solidity embeds constructor immutables in the deployed runtime bytecode, so a
contract with immutables (EWBUnmintedRightsVault.oracle, EWBMintingRightsAuthority's
owner/implementation/vault) never has the template runtime hash on chain. This
script takes the compiled artifact's immutableReferences ranges, zeroes those
ranges in both the deployed code and the artifact's deployed bytecode, and
requires the masked bytecode to match byte-for-byte. For a contract without
immutables the exact bytecode must match. It also checks that the artifact's
template runtime hash equals the recorded manifest hash.

Reads only: no signing, no transaction, no broadcast.
"""
import hashlib
import json
import pathlib
import sys


def clean_hex(text):
    raw = text.strip()
    if raw.startswith("0x"):
        raw = raw[2:]
    if not raw or any(c not in "0123456789abcdefABCDEF" for c in raw) or len(raw) % 2:
        raise SystemExit("malformed bytecode hex")
    return bytes.fromhex(raw)


def immutable_ranges(artifact):
    refs = artifact.get("deployedBytecode", {}).get("immutableReferences")
    if refs is None:
        refs = artifact.get("immutableReferences", {})
    ranges = []
    if isinstance(refs, dict):
        for entries in refs.values():
            for entry in entries or []:
                ranges.append((int(entry["start"]), int(entry["length"])))
    ranges.sort()
    return ranges


def main():
    if len(sys.argv) < 5:
        raise SystemExit(
            "usage: check-deployed-runtime.py <name> <artifact.json> <deployed-hex> <expected-template-sha256>"
        )
    name = sys.argv[1]
    artifact = json.loads(pathlib.Path(sys.argv[2]).read_text())
    deployed = clean_hex(sys.argv[3])
    expected_template_sha = sys.argv[4].strip().lower()

    template_obj = artifact.get("deployedBytecode", {})
    template_hex = template_obj.get("object") if isinstance(template_obj, dict) else template_obj
    if not template_hex:
        template_hex = artifact.get("deployedBytecodeObject", "")
    template = clean_hex(template_hex)

    if len(template) != len(deployed):
        raise SystemExit(
            "RUNTIME_LENGTH_MISMATCH %s deployed=%d template=%d" % (name, len(deployed), len(template))
        )

    template_sha = hashlib.sha256(template).hexdigest()
    if template_sha != expected_template_sha:
        raise SystemExit(
            "TEMPLATE_HASH_MISMATCH %s artifact=%s recorded=%s" % (name, template_sha, expected_template_sha)
        )

    ranges = immutable_ranges(artifact)
    masked_deployed = bytearray(deployed)
    masked_template = bytearray(template)
    for start, length in ranges:
        if start < 0 or length <= 0 or start + length > len(deployed):
            raise SystemExit("BAD_IMMUTABLE_RANGE %s start=%d length=%d" % (name, start, length))
        masked_deployed[start : start + length] = b"\x00" * length
        masked_template[start : start + length] = b"\x00" * length

    if bytes(masked_deployed) != bytes(masked_template):
        for i in range(len(masked_deployed)):
            if masked_deployed[i] != masked_template[i]:
                raise SystemExit(
                    "RUNTIME_MISMATCH %s byte=%d deployed=0x%02x template=0x%02x"
                    % (name, i, masked_deployed[i], masked_template[i])
                )
        raise SystemExit("RUNTIME_MISMATCH %s" % name)

    deployed_sha = hashlib.sha256(deployed).hexdigest()
    print(
        "PASS %s bytes=%d templateSha256=%s deployedSha256=%s immutableRanges=%s"
        % (name, len(deployed), template_sha, deployed_sha, json.dumps(ranges))
    )


if __name__ == "__main__":
    main()
