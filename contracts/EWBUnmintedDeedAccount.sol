// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/// @title EWBUnmintedDeedAccount
/// @notice ERC-6551 account implementation for the unminted rights #761 and
///         #871. Standard ERC-6551 accounts derive signing authority from the
///         NFT owner; an unminted token has no owner, so this account names its
///         signing authority in its own code: the controller (Ballet) and an
///         independent co-approver. Both must approve through ERC-1271 (dual
///         approval), and every execution carries a nonce so a signature cannot
///         be replayed. The token binding is read from the registry's appended
///         footer, as the standard requires.
///
/// @dev Source only: nothing deployed or signed here. Deploy the implementation
///      once, then create the #761 and #871 accounts through the canonical
///      ERC-6551 registry; the account addresses derive from this implementation
///      and the ERC-1167 footer carries chain 1, the EWB NFT and the token id.
contract EWBUnmintedDeedAccount {
    bytes32 private constant DOMAIN_TYPEHASH =
        keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");
    bytes32 private constant EXECUTION_TYPEHASH =
        keccak256("Execution(bytes32 callHash,uint256 nonce)");
    bytes32 private constant NAME_HASH = keccak256("EWB Unminted Deed Account");
    bytes32 private constant VERSION_HASH = keccak256("1");
    bytes4 private constant ERC1271_MAGIC = 0x1626ba7e;
    uint256 private constant SECP256K1_HALF_ORDER =
        0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0;

    address public immutable controller;
    address public immutable coApprover;

    uint256 public nonce;
    uint256 public state;

    event Executed(address indexed to, uint256 value, bytes32 callHash, uint256 nonce);
    event StateBumped(uint256 state);

    error Unauthorized();
    error ZeroAddress();
    error InvalidSignature();
    error CallFailed(bytes reason);
    error OnlyCall();

    constructor(address controller_, address coApprover_) {
        if (controller_ == address(0) || coApprover_ == address(0)) revert ZeroAddress();
        controller = controller_;
        coApprover = coApprover_;
    }

    receive() external payable {}

    /// @notice The token this account is bound to, read from the ERC-1167 footer
    ///         appended by the ERC-6551 registry (chainId at 0x4d).
    function token() public view returns (uint256 chainId, address tokenContract, uint256 tokenId) {
        bytes memory footer = new bytes(0x60);
        assembly {
            extcodecopy(address(), add(footer, 0x20), 0x4d, 0x60)
        }
        return abi.decode(footer, (uint256, address, uint256));
    }

    function domainSeparator() public view returns (bytes32) {
        return keccak256(abi.encode(DOMAIN_TYPEHASH, NAME_HASH, VERSION_HASH, block.chainid, address(this)));
    }

    /// @notice Typed digest bound to this account, this nonce and the intended call.
    function executionDigest(bytes32 callHash) public view returns (bytes32) {
        bytes32 structHash = keccak256(abi.encode(EXECUTION_TYPEHASH, callHash, nonce));
        return keccak256(abi.encodePacked(hex"1901", domainSeparator(), structHash));
    }

    /// @notice Dual ERC-1271 approval: the digest must carry a valid signature
    ///         from both the controller and the independent co-approver
    ///         (65-byte ECDSA signatures concatenated, controller first).
    function isValidSignature(bytes32 digest, bytes calldata signature) external view returns (bytes4) {
        if (signature.length != 130) return bytes4(0);
        if (!_valid(controller, digest, signature[0:65])) return bytes4(0);
        if (!_valid(coApprover, digest, signature[65:130])) return bytes4(0);
        return ERC1271_MAGIC;
    }

    function _valid(address signer, bytes32 digest, bytes calldata signature) private pure returns (bool) {
        bytes32 r;
        bytes32 s;
        uint8 v;
        assembly {
            r := calldataload(signature.offset)
            s := calldataload(add(signature.offset, 32))
            v := byte(0, calldataload(add(signature.offset, 64)))
        }
        if (uint256(s) > SECP256K1_HALF_ORDER || (v != 27 && v != 28)) return false;
        return ecrecover(digest, v, r, s) == signer;
    }

    /// @notice Execute a call as the account. The controller submits the call
    ///         with the dual signature for its digest; the nonce advances so a
    ///         replayed signature is refused.
    function execute(address to, uint256 value, bytes calldata data, bytes calldata approval)
        external
        payable
        returns (bytes memory result)
    {
        if (msg.sender != controller) revert Unauthorized();
        bytes32 callHash = keccak256(abi.encode(to, value, data, nonce));
        bytes32 digest = executionDigest(callHash);
        if (approval.length != 130 || !_valid(controller, digest, approval[0:65])
            || !_valid(coApprover, digest, approval[65:130])) revert InvalidSignature();
        nonce += 1;
        state += 1;
        (bool ok, bytes memory returned) = to.call{value: value}(data);
        if (!ok) revert CallFailed(returned);
        emit Executed(to, value, callHash, nonce);
        return returned;
    }

    /// @notice Signed state change used as the account's ERC-6551 state read.
    function bumpState() external {
        state += 1;
        emit StateBumped(state);
    }
}
