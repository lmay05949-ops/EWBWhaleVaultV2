"""ERC-6551 activation REVIEW ONLY. No transaction preparation or publication."""
import hashlib
import json
import os
import re
import subprocess

OWNER = "0xc82A59594560A3010F336ebe2e9CC4794DCD46cf"
RPC = "https://ethereum-rpc.publicnode.com"
CERTIFIED_CREATION_SHA256 = "77cbc46abd0bcb8af9a8c9b3ba6194a836dd8cbd1b991f3ed2ed79be662f2419"
CERTIFIED_RUNTIME_SHA256 = "fb7a7b30869efd1d498eac6ee17402930a5fd42d0dd017496fa4e609537909ce"
LOCK_SECONDS = 63072000
FROZEN_RIGHTS = (636, 640)
REVIEW_ACCOUNTS = (5919, 761, 871)
POLICY = {
    "PUBLISH_BATCH": "false", "FINANCIAL_STATUS": "HOLD",
    "SIGNING": "DISABLED", "BROADCAST": "DISABLED",
}
ADDR = re.compile(r"0x[0-9a-fA-F]{40}")
HEX = re.compile(r"0x(?:[0-9a-fA-F]{2})*")


def enforce_policy(env):
    if any(env.get(key) != val for key, val in POLICY.items()):
        raise RuntimeError("FAIL_CLOSED: review policy absent or changed")


def address(value):
    if not isinstance(value, str) or not ADDR.fullmatch(value) or int(value, 16) == 0:
        raise ValueError("FAIL_CLOSED: invalid address")
    return value


def bytecode(value):
    if not isinstance(value, str) or not HEX.fullmatch(value):
        raise ValueError("FAIL_CLOSED: malformed bytecode")
    return value.lower()


def digest(value):
    # Matches the certified artifacts' SHA-256 of canonical 0x-prefixed hex text.
    return hashlib.sha256(bytecode(value).encode("ascii")).hexdigest()


def spec():
    return {
        "kind": "NON_EXECUTABLE_REQUIREMENTS",
        "target": None,
        "targetVerified": False,
        "facilityValueUsdc": "20000000000",
        "maxAggregateOutstandingUsdc": "20000000000",
        "drawdownUsdc": "20000000000",
        "recipient": OWNER,
        "settlementAccountId": "5919",
        "settlementAccount": None,
        "settlementAccountVerified": False,
        "delegateeVerification": {
            "proposedDelegatee": "0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D",
            "observedBlock": 26728949,
            "runtimeCodeBytes": 8069,
            "runtimeKeccak256": "0xb38cb7608c88db044069f0c9c58ea3f681075de885f601c49bad82cc7d786dab",
            "runtimeSha256HexText": "cdbe5d7e0b12bb802dc88e814797c9883752133cde5447759ae9a03cccbf3dce",
            "verifiedName": "EWBMintingRightsVault",
            "abiMatch": False,
            "missingFunctions": [
                "POOL()", "recipient()", "USDC_DEBT()", "borrowCap()",
                "totalOutstanding()", "outstanding(address)", "borrowFor(address,uint256)"
            ],
            "accessControl": {
                "owner": OWNER,
                "whaleVault": "0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529",
                "paused": False,
                "deltaVault": "0xb4145e014A8338531f136FE73ECFed0dd452BA57"
            },
            "aaveDelegation": {
                "debtToken": "0x72E95b8931767C79bA4EeE721354d6E99a61D004",
                "borrowAllowanceFromBallet": "10000000000",
                "borrowAllowanceFromSettlementAccount": "0",
                "delegateeCollateralBase": "0",
                "delegateeDebtBase": "0",
                "settlementAccountCollateralBase": "0"
            },
            "accepted": False,
            "verdict": "NOT_A_DRAWDOWN_DELEGATEE",
            "reason": "EWBMintingRightsVault borrows on behalf of itself and exposes no borrowFor, borrowCap, totalOutstanding, recipient, POOL or USDC_DEBT; the live 10,000 USDC delegation is from Ballet, not the #5919 account, and has no 20,000 USDC settlement-account delegation.",
            "verificationScript": "scripts/verify-delegatee-runtime.py"
        },
        "wiring20k": {
            "kind": "UNSIGNED_REVIEW_SPEC_ONLY",
            "sourceAccount": "0xf7Cb755354D758d15860ead4965da7095bFc6EE9",
            "sourceTokenId": "5919",
            "sourceOwnerRequired": OWNER,
            "targetDelegatee": "0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D",
            "amountUsdc": "20000000000",
            "classification": "APPROVE_DELEGATION_CAP_NOT_FUNDED_BALANCE",
            "capIsSingleApproval": True,
            "backingBasis": "DEED_LIQUIDATION_VALUE",
            "backingOnChainVerified": False,
            "backingNote": "20,000 USDC policy cap against the deed liquidation value; not verified on-chain.",
            "debtToken": "0x72E95b8931767C79bA4eEe721354d6E99a61D004",
            "innerCalldata": "0xc04a8a100000000000000000000000002e4c26b33ae96823e1c37cdbcb28df0169a2738d00000000000000000000000000000000000000000000000000000004a817c800",
            "wrappedInExecute": True,
            "executePreviewOnly": True,
            "settlementRecipient": None,
            "settlementDecision": "UNRESOLVED: whether 20,000 USDC stays at the delegatee or returns to Ballet 0xc82A...46cf",
            "preconditions": [
                "implementation 0x21d225a0AADD360d41E79a1D527f5f3348E7D13F runtime bytecode matches certified hash",
                "#5919 account owner() is Ballet 0xc82A...46cf",
                "WETH collateral supplied on behalf of the delegator before any drawdown",
            ],
        },
    }


def review(*, block, chain_id, nonce, latest_nonce, pending_nonce, gas_price,
           implementation, implementation_source, creation_sha, runtime_sha,
           deployed_code_bytes, deployed_runtime_sha):
    if chain_id != 1 or type(block) is not int or block <= 0:
        raise ValueError("FAIL_CLOSED: invalid chain or block")
    if any(type(n) is not int or n < 0 for n in (nonce, latest_nonce, pending_nonce)):
        raise ValueError("FAIL_CLOSED: invalid nonce")
    if type(deployed_code_bytes) is not int or deployed_code_bytes < 0:
        raise ValueError("FAIL_CLOSED: invalid code length")
    address(implementation)
    if implementation_source not in ("predicted from snapshot nonce", "explicit review candidate"):
        raise ValueError("FAIL_CLOSED: invalid implementation source")
    checks = {
        "certifiedCreationHash": creation_sha == CERTIFIED_CREATION_SHA256,
        "certifiedRuntimeHash": runtime_sha == CERTIFIED_RUNTIME_SHA256,
        "implementationHasCode": deployed_code_bytes > 0,
        "deployedRuntimeMatchesCertified": deployed_code_bytes > 0
            and deployed_runtime_sha == CERTIFIED_RUNTIME_SHA256,
        "nonceConsistent": nonce == latest_nonce == pending_nonce,
    }
    runtime_verified = all(checks[k] for k in (
        "certifiedCreationHash", "certifiedRuntimeHash", "implementationHasCode",
        "deployedRuntimeMatchesCertified"))
    # Neither a matching bytecode hash nor a caller-supplied candidate is
    # authority. This review branch deliberately has no activation transition.
    return {
        "status": "BLOCKED_DRY_RUN", "chainId": chain_id, "block": block,
        "owner": OWNER, "nonce": nonce,
        "financialStatus": "HOLD", "publishBatch": False,
        "signingEnabled": False, "broadcastEnabled": False,
        "gasPriceAdvisoryWei": str(gas_price) if gas_price is not None else None,
        "nonceCheck": {"snapshot": nonce, "latest": latest_nonce, "pending": pending_nonce,
                       "matches": checks["nonceConsistent"]},
        "deploymentGate": {
            "implementation": implementation,
            "implementationSource": implementation_source,
            "deployedCodeBytes": deployed_code_bytes,
            "hasCode": checks["implementationHasCode"],
            "expectedRuntimeSha256": CERTIFIED_RUNTIME_SHA256,
            "runtimeMatchesCertified": checks["deployedRuntimeMatchesCertified"],
            "implementationVerified": runtime_verified,
            "checks": checks,
            "deploymentAllowed": False, "accountsAllowed": False,
        },
        "accountActivationGate": {
            "accountsAllowed": False, "authorityVerified": False,
            "authenticatedForkCertified": False, "reason": "REVIEW_HOLD",
            "reviewAccountIds": list(REVIEW_ACCOUNTS),
            "frozenRights": list(FROZEN_RIGHTS), "lockDurationSeconds": LOCK_SECONDS,
        },
        "financialGate": {"drawdownAllowed": False, "fundingVerified": False,
                          "lienEnforcementVerified": False, "separateApproval": False},
        "drawdownWiringSpec": spec(), "drawdownWiring": None,
        "lienEnforcement": {"transactions": [], "claimLien": "FAIL_CLOSED",
            "note": "#761 and #871 cannot setLien before minting. No controller is authorised by this review."},
        "transactions": [],
        "notes": ["Nonces and gas are diagnostic only; re-read before any separately authorised signing.",
                  "No executable calldata, transaction, signing trigger or file publication is produced.",
                  "Runtime verification does not grant account or financial activation."],
    }


def command(*args):
    # No cast send, forge script, estimates, signing or write operations.
    return subprocess.run(args, capture_output=True, text=True, check=True,
                          timeout=60).stdout.strip()


def cast(*args):
    return command("cast", *args)


def token(s):
    return s.split()[0]


def main():
    enforce_policy(os.environ)
    block = int(token(cast("block-number", "--rpc-url", RPC)))
    chain_id = int(token(cast("chain-id", "--rpc-url", RPC)))
    if chain_id != 1:
        raise RuntimeError("FAIL_CLOSED: not Ethereum Mainnet")
    def nonce_at(tag):
        return int(token(cast("nonce", "--rpc-url", RPC, "--block", str(tag), OWNER)))
    nonce = nonce_at(block)
    gas = token(cast("gas-price", "--rpc-url", RPC))
    candidate = os.environ.get("IMPLEMENTATION_CANDIDATE", "").strip()
    if candidate:
        impl = address(candidate)
        source = "explicit review candidate"
    else:
        matches = ADDR.findall(cast("compute-address", "--nonce", str(nonce), OWNER))
        if not matches:
            raise RuntimeError("FAIL_CLOSED: cannot derive implementation candidate")
        impl = address(matches[-1])
        source = "predicted from snapshot nonce"
    contract = "contracts/EWBTokenBoundAccount.sol:EWBTokenBoundAccount"
    creation_sha = digest("".join(command("forge", "inspect", contract, "bytecode").split()))
    runtime_sha = digest("".join(command("forge", "inspect", contract, "deployedBytecode").split()))
    code = bytecode(token(cast("code", "--rpc-url", RPC, "--block", str(block), impl)))
    result = review(block=block, chain_id=chain_id, nonce=nonce,
        latest_nonce=nonce_at("latest"), pending_nonce=nonce_at("pending"), gas_price=gas,
        implementation=impl, implementation_source=source, creation_sha=creation_sha,
        runtime_sha=runtime_sha, deployed_code_bytes=(len(code)-2)//2,
        deployed_runtime_sha=digest(code))
    # Console-only diagnostic, never written as an unsigned payload or artifact.
    print(json.dumps(result, indent=2))
    if not result["deploymentGate"]["checks"]["certifiedCreationHash"] or not result["deploymentGate"]["checks"]["certifiedRuntimeHash"]:
        raise RuntimeError("FAIL_CLOSED: local artifact certification mismatch")


if __name__ == "__main__":
    main()
