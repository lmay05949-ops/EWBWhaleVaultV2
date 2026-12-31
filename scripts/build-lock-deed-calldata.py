#!/usr/bin/env python3
"""Build the exact step-12 lockDeedRights calldata at signing time.

Usage:
    python3 scripts/build-lock-deed-calldata.py <expiresAt-unix-seconds>

expiresAt must be >= signing block timestamp + 730 days (63,072,000 s); add a
small margin for block time. Prints the ready-to-submit calldata for
EWBUnmintedRightsVault.lockDeedRights([761,871], purpose, expiresAt)
(selector 0x4bf1c643). Signs, deploys and broadcasts nothing.
"""
import sys

SELECTOR = "4bf1c643"
RIGHT_761 = 761
RIGHT_871 = 871
PURPOSE = "EWB minting-rights deed: unminted rights 761 and 871, 315 ETH each, 630 ETH combined, 730 days"
TERM_SECONDS = 730 * 24 * 3600


def word(value):
    return format(value, "064x")


def word_address(address):
    a = address.lower().replace("0x", "")
    if len(a) != 40:
        raise SystemExit("bad address")
    return "0" * 24 + a


def main():
    if len(sys.argv) != 2 or not sys.argv[1].isdigit():
        raise SystemExit("usage: build-lock-deed-calldata.py <expiresAt-unix-seconds>")
    expires_at = int(sys.argv[1])
    if expires_at < TERM_SECONDS:
        raise SystemExit("expiresAt too small to be a unix timestamp")
    purpose = PURPOSE.encode("utf-8")
    if len(purpose) % 32 != 0:
        padded = purpose + b"\x00" * (32 - len(purpose) % 32)
    else:
        padded = purpose
    # abi.encode(uint256[] [761,871], string purpose, uint256 expiresAt):
    # head = offset(array)=0x60, offset(string)=0xc0, expiresAt
    encoded = (
        word(0x60)
        + word(0xC0)
        + word(expires_at)
        + word(2)
        + word(RIGHT_761)
        + word(RIGHT_871)
        + word(len(purpose))
        + padded.hex()
    )
    print("0x" + SELECTOR + encoded)


if __name__ == "__main__":
    main()
