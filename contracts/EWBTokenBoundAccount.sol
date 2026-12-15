// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/// @title EWBTokenBoundAccount
/// @notice An ERC-6551 token-bound account as the standard defines it, and the
///         account each ring-fenced token uses in EWBWhaleVaultV2.
///
/// @dev The data is the constant footer the ERC-6551 registry appends to the
///      ERC-1167 proxy: salt (0x2d), chainId (0x4d), tokenContract (0x6d),
///      tokenId (0x8d). `token()` copies it back from the account's own code,
///      as the standard's reference implementation does.
interface IERC6551Account {
    receive() external payable;

    function token()
        external
        view
        returns (uint256 chainId, address tokenContract, uint256 tokenId);

    function state() external view returns (uint256);

    function isValidSigner(address signer, bytes calldata context)
        external
        view
        returns (bytes4 magicValue);
}

interface IERC6551Executable {
    function execute(address to, uint256 value, bytes calldata data, uint8 operation)
        external
        payable
        returns (bytes memory);
}

contract EWBTokenBoundAccount {
    bytes4 private constant MAGIC_IS_VALID_SIGNER = 0x523e3260;
    bytes4 private constant MAGIC_ERC1271 = 0x1626ba7e;
    uint256 private constant OP_CALL = 0;

    uint256 public state;

    receive() external payable {}

    /// @notice The token this account is bound to, read from its own code.
    function token() public view returns (uint256 chainId, address tokenContract, uint256 tokenId) {
        bytes memory footer = new bytes(0x60);
        assembly {
            extcodecopy(address(), add(footer, 0x20), 0x4d, 0x60)
        }
        return abi.decode(footer, (uint256, address, uint256));
    }

    /// @notice The current holder of the bound token is the valid signer.
    function isValidSigner(address signer, bytes calldata) external view returns (bytes4) {
        (uint256 chainId, address tokenContract, uint256 tokenId) = token();
        if (chainId != block.chainid || tokenContract == address(0)) return bytes4(0);
        if (signer.code.length == 0 && signer == _ownerOf(tokenContract, tokenId)) {
            return MAGIC_IS_VALID_SIGNER;
        }
        return bytes4(0);
    }

    /// @notice A call, from the holder only, and every call bumps `state`.
    function execute(address to, uint256 value, bytes calldata data, uint8 operation)
        external
        payable
        returns (bytes memory result)
    {
        if (msg.sender != owner()) revert NotOwner();
        if (operation != OP_CALL) revert OnlyCall();

        unchecked {
            ++state;
        }

        bool success;
        (success, result) = to.call{value: value}(data);
        if (!success) {
            assembly {
                revert(add(result, 32), mload(result))
            }
        }
    }

    /// @notice ERC-1271: a valid signer over `hash`, verified by the token's
    ///         holder. `signature` is a 65-byte `(r, s, v)`.
    function isValidSignature(bytes32 hash, bytes calldata signature)
        external
        view
        returns (bytes4)
    {
        if (signature.length != 65) return bytes4(0);
        bytes32 r = bytes32(signature[0:32]);
        bytes32 s = bytes32(signature[32:64]);
        uint8 v = uint8(signature[64]);
        if (v < 27) v += 27;
        if (s > 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0) {
            return bytes4(0);
        }
        address recovered = ecrecover(hash, v, r, s);
        if (recovered == address(0)) return bytes4(0);
        (uint256 chainId, address tokenContract, uint256 tokenId) = token();
        if (chainId != block.chainid) return bytes4(0);
        return recovered == _ownerOf(tokenContract, tokenId) ? MAGIC_ERC1271 : bytes4(0);
    }

    function owner() public view returns (address) {
        (uint256 chainId, address tokenContract, uint256 tokenId) = token();
        if (chainId != block.chainid || tokenContract == address(0)) return address(0);
        return _ownerOf(tokenContract, tokenId);
    }

    function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
        return interfaceId == 0x01ffc9a7 // ERC-165
            || interfaceId == 0x6faff5f1 // IERC6551Account
            || interfaceId == 0x51945447; // IERC6551Executable
    }

    function _ownerOf(address tokenContract, uint256 tokenId)
        private
        view
        returns (address account)
    {
        (bool ok, bytes memory result) =
            tokenContract.staticcall(abi.encodeWithSelector(0x6352211e, tokenId)); // ownerOf(uint256)
        if (ok && result.length >= 32) account = abi.decode(result, (address));
    }

    error NotOwner();
    error OnlyCall();
}
