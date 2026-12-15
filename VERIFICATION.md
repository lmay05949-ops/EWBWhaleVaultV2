# Etherscan verification: what is known, what it needs, and what is honest

Etherscan verification recompiles a source and compares the result with the code
already deployed. It does not deploy, modify or sign anything. This note records
what the deployed bytecode says, what is missing, and what can and cannot be
submitted.

## 1. What the bytecode settles

| Read | Value | Source |
| --- | --- | --- |
| compiler | **solc 0.8.19** (`0x000813`) | the CBOR metadata tail |
| metadata hash | `0x4d6e9ed0409c7798d0ee2c78eb3a9eec0b2e324dfdb9da3cf34109a6dd5987f7` | the same tail, IPFS |
| constructor argument | `0x5A82A37899219f58cBd21D7F1873554eb5A21bEe`, the oracle | the creation code's last word |
| baked-in address | `0xc82a59594560a3010f336ebe2e9cc4794dcd46cf`, the owner | `PUSH20` in both code bodies |
| selectors | the dispatcher's own table (`0x4cbc311e`, `0xe87d55fa`, `0x9828e118`, `0xd56d0faa`, `0x7dc0d1d0`, `0x8da5cb5b`, `0x5c975abb`, `0x8456cb59`, `0x3f4ba83a`, `0xd68f4dd1`, …) | the runtime code |

Still unknown until the metadata JSON is fetched: the optimizer runs, `via-ir`,
the EVM version, and every source's keccak. The IPFS hash above is the CID's
digest; it resolves to the metadata JSON through any IPFS gateway.

## 2. The obstacle, stated plainly

An **exact match** needs a source that compiles to the same bytecode. The metadata
tail is a hash of the metadata JSON, and that JSON contains the keccak of every
source file — so a reconstructed source has a different metadata hash even when it
behaves identically. Exact-match verification of a reconstruction therefore fails
on the metadata, and that is not a fault of the source.

There is no source in Sourcify or Etherscan for `0x7B9f…9A08`, and none in this
project, so an exact match cannot be produced here. What can be produced is a
**reconstruction**: a source that compiles with solc 0.8.19 to the same ABI and the
same selector set, labelled as a reconstruction and never submitted as the original.

## 3. What can be submitted, and by whom

Etherscan verification needs an Etherscan account and API key, and a submission is
the owner's. Nothing here posts to Etherscan.

1. **Read the metadata JSON** from the IPFS hash above, and record the optimizer
   runs, `via-ir` and EVM version it names, with its own source keccaks.
2. **Compare the reconstruction's selector table** with the deployed dispatcher's —
   a match on every selector is an ABI-equivalent reconstruction, and that is all.
3. **Submit as Standard-Json-Input** with solc `0.8.19+commit.7dd6c8da` and the
   settings from step 1; constructor arguments ABI-encoded:
   `0000000000000000000000005a82a37899219f58cbd21d7f1873554eb5a21bee`.
4. **Read the result honestly**: a metadata-mismatch answer says the source is not
   the original; a partial (similar) match says the logic matches at the metadata
   and differs elsewhere. Neither is a claim that the original source was recovered.

## 4. The routes to the original source

- the creator `0x77a974007F5cC9fBae2ef9BF8574BEFCEA902ecC`, who deployed it in
  transaction `0x776af335…c0bd`;
- a Sourcify or Etherscan match once someone published the source;
- nothing in this project, which holds the interface and the bytecode's readings.

Until one of those exists, the truthful status is: interface reconstructed,
bytecode read, **no verified source**, and no Etherscan exact match claimed.
