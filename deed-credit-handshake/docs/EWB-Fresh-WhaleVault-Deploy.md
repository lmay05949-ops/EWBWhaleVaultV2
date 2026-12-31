# Fresh WhaleVault — what is needed to deploy and verify it

Status: **HOLD.** Nothing signed, broadcast or verified. Ballet's nonce is 716
at block 26,751,608, so `0x33723E0170855806f7782677c7A618f3d9087EC3` (nonce 702)
can no longer be the address. If the owner's ten-transaction sequence runs in
order (`approveDelegation(0x2E4C…2738D, 855162000)` at 716, `setManualFloor` at
717, this creation at 718) the predicted vault is
`0x12ef80959BcA4E9144f4cb8d526ccf3FdcbB21bB`; it has no code yet and the receipt
is what counts.

## What an operator needs

1. **The deployment bytecode** of `EWBWhaleVault` compiled from the exact
   verified source of `0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529` (Sourcify
   matchId 51382923, exact match; the same source is on Etherscan's Code tab):
   - `contracts/EWBWhaleVault.sol`
   - `@openzeppelin/contracts/security/Pausable.sol`
   - `@openzeppelin/contracts/security/ReentrancyGuard.sol`
   - `@openzeppelin/contracts/utils/Context.sol`
   - Compiler: `v0.8.19+commit.7dd6d404`, `evmVersion: "paris"`, optimizer
     enabled `runs: 200`, `viaIR: true`, metadata `bytecodeHash: "ipfs"`,
     remappings `[]`.
   The workflow `.github/workflows/fresh-whale-vault-build.yml` fetches those
   exact sources from Sourcify, builds them with Foundry using these settings,
   and uploads the artifact `fresh-whale-vault-build` containing:
   - `creation.hex` — the creation bytecode (no constructor args)
   - `runtime.hex` — the deployed bytecode
   - `constructor-args.hex` — the ABI-encoded constructor argument
   - `standard-json-input.json` — Etherscan Solidity (Standard-Json-Input) source
   - `sha256.txt` — hashes of the above
   If the settings match V1 exactly the runtime keccak is V1's
   `0x707a799d742699c8cc9de97dbeef46d02638919c3407b73f2a880c961fbf0e27`; the
   workflow prints both to compare.
2. **The constructor argument** (single `address _oracle`):
   `0x0000000000000000000000005a82a37899219f58cbd21d7f1873554eb5a21bee`
   (the existing EWBGorillaOracle). Deployment data = `creation.hex` followed by
   that 32-byte word.
3. **The signed Ballet creation transaction.** Ballet
   `0xc82A59594560A3010F336ebe2e9CC4794DCD46cf` is the exclusive signer. Ballet
   sends one contract-creation transaction on chainId 1 with the deployment data
   above (gas from the wallet; 0.014300 ETH was there at block 26,751,608). Nothing
   else can create the address.
4. **After it is mined:** the address is the receipt's `contractAddress`
   (`0x12ef…21bB` if this is nonce 718); confirm
   `cast code` is not `0x`; read its runtime `extcodehash` — that actual value
   is `whaleHash_` for the wrapper (it equals V1's hash only if the bytecode is
   identical). Etherscan Verify & Publish: Solidity (Standard-Json-Input),
   address from the receipt, paste `standard-json-input.json`, constructor arg
   above.
5. Then the sequence on the new vault (all Ballet): `setTokenTiers([761,871],[0,0])`,
   `lockMintingRights([761,871], purpose, expiry ≥ now + 730d)` → lock ID 1, face
   630 ETH. Put the deed commitment in the `purpose` string so Etherscan shows it
   — e.g. `EWB Deed Security Pledge | deed=0x<keccak256 of signed deed> | evidence=0x<keccak256 of evidence>`;
   it appears in the transaction input, the `MintingRightsLocked` event and
   `getLock(1).purpose` on Read Contract. The wrapper holds the same deedHash,
   evidenceHash and termsHash in state after `authorizeFunding` +
   `bindAndDrawAsBallet` (visible on Etherscan Read Contract and the `DeedBound`
   event). Full deed text is not on Etherscan unless stored in the string or a
   registry; the keccak256 hash is the on-chain deed commitment. Oracle
   `setManualFloor(315000000000000000000)` first and keep `ewbPool` unset.

No private key, seed or signature is stored in the repository. Nothing has been
signed or broadcast.
