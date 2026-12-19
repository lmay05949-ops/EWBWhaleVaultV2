// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/// @title EWBSignOnlyUSDC
/// @notice The sign-only contract: it builds the EIP-712 digest for one
///         delegation and checks the signature against it. It holds no token, has
///         no payable function and declares no function that moves USDC — the
///         only thing it can ever produce is a signature check.
///
/// @dev The values are this project's own, read 2026-12-14:
///      - the token is the USDC variable debt token
///        0x72E95b8931767C79bA4EeE721354d6E99a61D004;
///      - its `name()` is "Aave Ethereum Variable Debt USDC" and `version` "1";
///      - the type is `DelegationWithSig(address delegatee,uint256 value,
///        uint256 nonce,uint256 deadline)`, the typehash the token declares;
///      - the value is 10,000 USDC (10000000000), the cap itself: one base unit
///        more (10000000001) reverts, so the cap is a ceiling, not an average.
///      The nonce is never stored here: it is read from the token's
///      `nonces(delegator)` by the caller, because a stored one goes stale and a
///      zero signs a different message.
contract EWBSignOnlyUSDC {
    address public constant DEBT_TOKEN = 0x72E95b8931767C79bA4EeE721354d6E99a61D004;
    address public constant DELEGATEE = 0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D;
    uint256 public constant VALUE = 10000000000; // 10,000 USDC, 6 decimals — the cap

    bytes32 public constant DOMAIN_TYPEHASH = keccak256(
        "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"
    );
    bytes32 public constant DELEGATION_TYPEHASH = keccak256(
        "DelegationWithSig(address delegatee,uint256 value,uint256 nonce,uint256 deadline)"
    );
    bytes32 public constant NAME_HASH = keccak256("Aave Ethereum Variable Debt USDC");
    bytes32 public constant VERSION_HASH = keccak256("1");

    /// @notice The EIP-712 domain separator for this token on chain 1.
    function domainSeparator() public pure returns (bytes32) {
        return keccak256(
            abi.encode(DOMAIN_TYPEHASH, NAME_HASH, VERSION_HASH, uint256(1), DEBT_TOKEN)
        );
    }

    /// @notice The struct hash: `delegatee`, the value, the nonce and the deadline.
    function structHash(uint256 nonce, uint256 deadline)
        public
        pure
        returns (bytes32)
    {
        return keccak256(
            abi.encode(DELEGATION_TYPEHASH, DELEGATEE, VALUE, nonce, deadline)
        );
    }

    /// @notice The digest the wallet signs: `\x19\x01 || domain || struct`.
    function digest(uint256 nonce, uint256 deadline) external pure returns (bytes32) {
        return keccak256(
            abi.encodePacked(bytes2(0x1901), domainSeparator(), structHash(nonce, deadline))
        );
    }

    /// @notice True only if `signature` (65 bytes, r/s/v) recovers `delegator`.
    ///         This is the whole of the contract: a check, not a transaction.
    function isValidSignature(
        address delegator,
        uint256 nonce,
        uint256 deadline,
        bytes calldata signature
    ) external pure returns (bool) {
        if (signature.length != 65) return false;
        bytes32 r = bytes32(signature[0:32]);
        bytes32 s = bytes32(signature[32:64]);
        uint8 v = uint8(signature[64]);
        if (v < 27) v += 27;
        if (s > 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0) {
            return false;
        }
        bytes32 d = keccak256(
            abi.encodePacked(bytes2(0x1901), domainSeparator(), structHash(nonce, deadline))
        );
        return ecrecover(d, v, r, s) == delegator && delegator != address(0);
    }
}
