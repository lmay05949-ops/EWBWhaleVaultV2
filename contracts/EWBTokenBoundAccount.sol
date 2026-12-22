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
    bytes4 private constant MAGIC_IS_VALID_SIGNER = 0x523e3260;    bytes4 private constant MAGIC_ERC1271 = 0x1626ba7e;
    uint256 private constant OP_CALL = 0;

    uint256 public state;

    /// @notice A second signer the holder names: the account is the wallet, and
    ///         the EOA that drives it is this. It must be set while the token is
    ///         still held by the EOA — once the token is in the account, owner()
    ///         is the account and only this signer can act.
    address public signer;

    /// @notice The holder that named `signer`. The signer is valid only while
    ///         that holder still owns the token, or while the token is held by
    ///         this account itself; a transfer to another owner ends it.
    address public signerHolder;

    /// @notice The lender's lien on the account (ERC-6551 collateral boundary).
    ///         `lienController` (the vault) may take up to `lienETH` of this
    ///         account's native ETH; while the lien is set, `execute` cannot
    ///         drop the account's ETH balance below `lienETH`. Zero means no
    ///         lien. The account's token holder may move the NFT to another
    ///         holder, which changes who controls this account; the lien stays
    ///         with the account, not with the holder, so a transfer does not
    ///         erase it.
    address public lienController;
    uint128 public lienETH;

    bool private _entered;

    event SignerSet(address indexed previousSigner, address indexed newSigner);
    event LienSet(address indexed controller, uint128 ethAmount);
    event LienReleased();

    error NotOwner();
    error OnlyCall();
    error LienExists();
    error NotLienController();
    error ZeroAddress();
    error ZeroLien();
    error LienTooLarge(uint256 amount, uint256 balance);
    error LienProtected(uint256 balanceETH, uint256 lienETH);
    error ZeroValue();
    error AboveLien(uint256 value, uint256 lienETH);
    error Reentrant();

    modifier nonReentrant() {
        if (_entered) revert Reentrant();
        _entered = true;
        _;
        _entered = false;
    }

    receive() external payable {}

    /// @notice Set the lender's lien, once, by the current token holder: the
    ///         controller may take up to `ethAmount` native ETH held here, and
    ///         no `execute` can reduce the ETH balance below it. The amount
    ///         must be present at that moment and non-zero.
    function setLien(address controller, uint128 ethAmount) external nonReentrant {
        if (lienController != address(0)) revert LienExists();
        address currentOwner = owner();
        if (currentOwner == address(0) || msg.sender != currentOwner) revert NotOwner();
        if (controller == address(0)) revert ZeroAddress();
        if (ethAmount == 0) revert ZeroLien();
        uint256 balance = address(this).balance;
        if (ethAmount > balance) revert LienTooLarge(ethAmount, balance);
        lienController = controller;
        lienETH = ethAmount;
        emit LienSet(controller, ethAmount);
    }

    /// @notice Release the lien without taking anything. Only the lien
    ///         controller may call it, so a holder cannot clear the lender's
    ///         lien while a debt is outstanding.
    function releaseLien() external nonReentrant {
        if (msg.sender != lienController) revert NotLienController();
        lienController = address(0);
        lienETH = 0;
        emit LienReleased();
    }

    /// @notice The lien controller takes the lien and makes one call (for
    ///         example the account's ETH transfer), bumping `state` and
    ///         releasing the lien in the same call. Only the lien controller
    ///         may call it. The recovery is limited to the recorded lien: a
    ///         non-zero value, no more than `lienETH`, sent to a non-zero
    ///         recipient. Any ETH above the lien stays in the account for
    ///         the holder.
    function claimLien(address to, uint256 value, bytes calldata data)
        external
        nonReentrant
        returns (bytes memory result)
    {
        if (msg.sender != lienController) revert NotLienController();
        if (to == address(0)) revert ZeroAddress();
        if (value == 0) revert ZeroValue();
        uint256 lien = lienETH;
        if (value > lien) revert AboveLien(value, lien);
        lienController = address(0);
        lienETH = 0;
        emit LienReleased();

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

    /// @notice Name a signer. Callable only by the current holder, so a
    ///         previous holder's signer cannot outlive the transfer of the
    ///         token to another owner.
    function setSigner(address newSigner) external {
        address currentOwner = owner();
        if (currentOwner == address(0) || msg.sender != currentOwner) revert NotOwner();
        emit SignerSet(signer, newSigner);
        signer = newSigner;
        signerHolder = currentOwner;
    }

    function _isValidSigner(address account) internal view returns (bool) {
        if (account == address(0)) return false;
        address currentOwner = owner();
        if (account == currentOwner) return true;
        if (signer != address(0) && account == signer && signerHolder != address(0)) {
            // Valid while the holder that named the signer still owns it, or
            // while the token is held by this account (no ownership cycle).
            if (signerHolder == currentOwner || currentOwner == address(this)) return true;
        }
        return false;
    }

    /// @notice The token this account is bound to, read from its own code.
    function token() public view returns (uint256 chainId, address tokenContract, uint256 tokenId) {
        bytes memory footer = new bytes(0x60);
        assembly {
            extcodecopy(address(), add(footer, 0x20), 0x4d, 0x60)
        }
        return abi.decode(footer, (uint256, address, uint256));
    }

    /// @notice The holder, or the signer named while the holder was the EOA.
    function isValidSigner(address candidate, bytes calldata) external view returns (bytes4) {
        (uint256 chainId, address tokenContract, uint256 tokenId) = token();
        if (chainId != block.chainid || tokenContract == address(0)) return bytes4(0);
        if (candidate.code.length == 0 && _isValidSigner(candidate)) {
            return MAGIC_IS_VALID_SIGNER;
        }
        return bytes4(0);
    }

    /// @notice A call, from the holder only, and every call bumps `state`.
    ///         While the lender's lien is set, the account's ETH balance may
    ///         not fall below `lienETH` through this call (so the holder of a
    ///         transferred NFT cannot strip the lender's backing); only the
    ///         lien controller's `claimLien` may go below it.
    function execute(address to, uint256 value, bytes calldata data, uint8 operation)
        external
        payable
        nonReentrant
        returns (bytes memory result)
    {
        if (!_isValidSigner(msg.sender)) revert NotOwner();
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

        uint256 lien = lienETH;
        if (lien != 0) {
            uint256 afterBalance = address(this).balance;
            if (afterBalance < lien) revert LienProtected(afterBalance, lien);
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
        address holder = _ownerOf(tokenContract, tokenId);
        // Self-held controlling deed: do not recursively call this account's
        // ERC-1271 endpoint. Only the previously registered signer may attest.
        if (holder == address(this)) {
            if (signer != address(0) && signerHolder != address(0) && recovered == signer) {
                return MAGIC_ERC1271;
            }
            return bytes4(0);
        }
        if (holder.code.length > 0) {
            (bool ok, bytes memory result) = holder.staticcall(
                abi.encodeWithSelector(0x1626ba7e, hash, signature)
            );
            if (ok && result.length >= 32 && abi.decode(result, (bytes4)) == MAGIC_ERC1271) {
                return MAGIC_ERC1271;
            }
            return bytes4(0);
        }
        if (_isValidSigner(recovered)) {
            return MAGIC_ERC1271;
        }
        return bytes4(0);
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
}
