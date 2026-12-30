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

    function token() external view returns (uint256 chainId, address tokenContract, uint256 tokenId);

    function state() external view returns (uint256);

    function isValidSigner(address signer, bytes calldata context) external view returns (bytes4 magicValue);
}

interface IERC6551Executable {
    function execute(address to, uint256 value, bytes calldata data, uint8 operation)
        external
        payable
        returns (bytes memory);
}

interface IERC20LienView {
    function balanceOf(address account) external view returns (uint256);
    function allowance(address owner, address spender) external view returns (uint256);
}

contract EWBTokenBoundAccount {
    address public constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    bytes4 private constant MAGIC_IS_VALID_SIGNER = 0x523e3260;
    bytes4 private constant MAGIC_ERC1271 = 0x1626ba7e;
    bytes4 private constant SELECTOR_APPROVE = 0x095ea7b3;
    bytes4 private constant SELECTOR_INCREASE_ALLOWANCE = 0x39509351;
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
    ///         `lienController` (the vault) may take up to `lienWETH` of this
    ///         account's WETH; while the lien is set, `execute` cannot drop the
    ///         account's WETH balance below `lienWETH`. Zero means no lien.
    ///         The account's token holder may move the NFT to another holder,
    ///         which changes who controls this account; the lien stays with the
    ///         account, not with the holder, so a transfer does not erase it.
    address public lienController;
    uint128 public lienWETH;

    /// @notice Every spender the account has ever approved on WETH, recorded
    ///         when the approval call goes out through `execute` or
    ///         `claimLien` (the only paths by which this account can call
    ///         WETH). `setLien` refuses while any recorded spender still has a
    ///         non-zero allowance, and while the lien is set `execute` refuses
    ///         any new WETH approval, so no allowance can pull WETH below the
    ///         lien after the balance check.
    address[] private _wethSpenders;
    mapping(address => bool) private _wethSpenderKnown;

    bool private _entered;

    // Separate, one-time, validation-only roles. No execution, lien or token ownership privileges.
    address private constant DEED_ADMIN = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant DEED_NFT = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address public deedAuthority;
    address public deedSigner;
    bool public deedSignerRevoked;

    error InvalidDeedRole();
    event DeedRoleConfigured(uint256 indexed id, address indexed authority, address indexed validationKey);
    event DeedRoleRevoked(address indexed validationKey);

    function _unmintedRight() private view returns (uint256) {
        (uint256 chain, address collection, uint256 id) = token();
        if (block.chainid != 1 || chain != 1 || collection != DEED_NFT || (id != 761 && id != 871)) return 0;
        (bool ok, bytes memory reason) = collection.staticcall(abi.encodeWithSelector(0x6352211e, id));
        if (
            ok
                || keccak256(reason)
                    != keccak256(abi.encodeWithSignature("Error(string)", "ERC721: owner query for nonexistent token"))
        ) return 0;
        return id;
    }

    /// Both accounts must first be registered on the same approved authority.
    /// Select two distinct validation keys. A revoked role cannot be re-enabled.
    function configureDeedRole(address authority, address validationKey) external {
        if (msg.sender != DEED_ADMIN) revert NotOwner();
        uint256 id = _unmintedRight();
        if (
            id == 0 || deedAuthority != address(0) || authority.code.length == 0 || validationKey == address(0)
                || validationKey == DEED_ADMIN || validationKey.code.length != 0
        ) revert InvalidDeedRole();
        IBoundDeedAuthority auth = IBoundDeedAuthority(authority);
        if (
            auth.owner() != DEED_ADMIN || auth.boundAccount(id) != address(this) || auth.deedHash() != 0
                || !auth.approvedImplementations(auth.implementation())
        ) revert InvalidDeedRole();
        address other = auth.boundAccount(id == 761 ? 871 : 761);
        if (other.code.length == 0 || other == address(this) || IBoundDeedPeer(other).deedSigner() == validationKey) {
            revert InvalidDeedRole();
        }
        address otherAuthority = IBoundDeedPeer(other).deedAuthority();
        if (otherAuthority != address(0) && otherAuthority != authority) revert InvalidDeedRole();
        deedAuthority = authority;
        deedSigner = validationKey;
        emit DeedRoleConfigured(id, authority, validationKey);
    }

    function revokeDeedRole() external {
        if (msg.sender != DEED_ADMIN && msg.sender != deedSigner) revert NotOwner();
        if (deedAuthority == address(0) || deedSignerRevoked) revert InvalidDeedRole();
        deedSignerRevoked = true;
        emit DeedRoleRevoked(deedSigner);
    }

    /// The envelope is deedId || r || s || v. Only the pinned authority can
    /// consume it, and only for its own domain-separated approval digest.
    function _deedSignature(bytes32 digest, bytes calldata sig) private view returns (bytes4) {
        if (
            deedSignerRevoked || deedAuthority == address(0) || msg.sender != deedAuthority || deedSigner == address(0)
                || deedSigner.code.length != 0
        ) return bytes4(0);
        uint256 id = _unmintedRight();
        if (id == 0) return bytes4(0);
        IBoundDeedAuthority auth = IBoundDeedAuthority(deedAuthority);
        if (auth.boundAccount(id) != address(this)) return bytes4(0);
        try auth.deedApprovalDigest(bytes32(sig[:32]), id) returns (bytes32 expected) {
            if (expected != digest) return bytes4(0);
        } catch {
            return bytes4(0);
        }
        bytes32 s = bytes32(sig[64:96]);
        uint8 v = uint8(sig[96]);
        if (v < 27) v += 27;
        if ((v != 27 && v != 28) || uint256(s) > 0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0) {
            return bytes4(0);
        }
        return ecrecover(digest, v, bytes32(sig[32:64]), s) == deedSigner ? MAGIC_ERC1271 : bytes4(0);
    }

    event SignerSet(address indexed previousSigner, address indexed newSigner);
    event LienSet(address indexed controller, uint128 wethAmount);
    event LienReleased();

    error NotOwner();
    error OnlyCall();
    error LienExists();
    error NotLienController();
    error ZeroAddress();
    error ZeroLien();
    error LienTooLarge(uint256 amount, uint256 balance);
    error LienProtected(uint256 balanceWETH, uint256 lienWETH);
    error WethAllowanceActive(address spender, uint256 allowance);
    error WethAllowanceLocked(address spender);
    error AboveLien(uint256 taken, uint256 lien);
    error Reentrant();

    modifier nonReentrant() {
        if (_entered) revert Reentrant();
        _entered = true;
        _;
        _entered = false;
    }

    receive() external payable {}

    /// @notice Set the lender's lien, once, by the current token holder: the
    ///         controller may take up to `wethAmount` WETH held here, and no
    ///         `execute` can reduce the WETH balance below it. The amount must
    ///         be present at that moment and non-zero.
    function setLien(address controller, uint128 wethAmount) external nonReentrant {
        if (lienController != address(0)) revert LienExists();
        address currentOwner = owner();
        if (currentOwner == address(0) || msg.sender != currentOwner) revert NotOwner();
        if (controller == address(0)) revert ZeroAddress();
        if (wethAmount == 0) revert ZeroLien();
        uint256 balance = IERC20LienView(WETH).balanceOf(address(this));
        if (wethAmount > balance) revert LienTooLarge(wethAmount, balance);
        // An allowance granted before the lien could pull the WETH out after
        // the lien is set, so every spender this account has approved must
        // have its allowance back at zero first (an existing-allowance bypass).
        uint256 spendersLength = _wethSpenders.length;
        for (uint256 i = 0; i < spendersLength; i++) {
            address spender = _wethSpenders[i];
            uint256 allowed = IERC20LienView(WETH).allowance(address(this), spender);
            if (allowed != 0) revert WethAllowanceActive(spender, allowed);
        }
        lienController = controller;
        lienWETH = wethAmount;
        emit LienSet(controller, wethAmount);
    }

    /// @notice Release the lien without taking anything. Only the lien
    ///         controller may call it, so a holder cannot clear the lender's
    ///         lien while a debt is outstanding.
    function releaseLien() external nonReentrant {
        if (msg.sender != lienController) revert NotLienController();
        lienController = address(0);
        lienWETH = 0;
        emit LienReleased();
    }

    /// @notice The lien controller takes the lien and makes one call (for
    ///         example the account's WETH `transfer` or `withdraw`), bumping
    ///         `state` and releasing the lien in the same call. Only the lien
    ///         controller may call it, and the value taken out of the account
    ///         in this call — WETH balance decrease plus ETH sent — may not
    ///         exceed the lien amount.
    function claimLien(address to, uint256 value, bytes calldata data)
        external
        nonReentrant
        returns (bytes memory result)
    {
        if (msg.sender != lienController) revert NotLienController();
        uint256 lien = lienWETH;
        if (to == WETH && _isApproval(data)) {
            revert WethAllowanceLocked(_approvalSpender(data));
        }
        uint256 wethBefore = IERC20LienView(WETH).balanceOf(address(this));
        uint256 ethBefore = address(this).balance;
        lienController = address(0);
        lienWETH = 0;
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

        if (to == WETH && _isApproval(data)) _trackSpender(_approvalSpender(data));

        uint256 wethAfter = IERC20LienView(WETH).balanceOf(address(this));
        uint256 ethAfter = address(this).balance;
        uint256 wethOut = wethBefore > wethAfter ? wethBefore - wethAfter : 0;
        uint256 ethOut = ethBefore > ethAfter ? ethBefore - ethAfter : 0;
        uint256 taken = wethOut + ethOut;
        if (taken > lien) revert AboveLien(taken, lien);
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
        (uint256 chainId, address tokenContract,) = token();
        if (chainId != block.chainid || tokenContract == address(0)) return bytes4(0);
        if (candidate.code.length == 0 && _isValidSigner(candidate)) {
            return MAGIC_IS_VALID_SIGNER;
        }
        return bytes4(0);
    }

    /// @notice A call, from the holder only, and every call bumps `state`.
    ///         While the lender's lien is set, the account's WETH balance may
    ///         not fall below `lienWETH` through this call (so the holder of a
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

        // While the lien is set, no WETH allowance may be granted: an
        // allowance given now would let its spender pull WETH below the lien
        // after this call's balance check.
        if (lienWETH != 0 && to == WETH && _isApproval(data)) {
            revert WethAllowanceLocked(_approvalSpender(data));
        }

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

        if (to == WETH && _isApproval(data)) _trackSpender(_approvalSpender(data));

        uint256 lien = lienWETH;
        if (lien != 0) {
            uint256 afterBalance = IERC20LienView(WETH).balanceOf(address(this));
            if (afterBalance < lien) revert LienProtected(afterBalance, lien);
        }
    }

    /// @notice ERC-1271: a valid signer over `hash`, verified by the token's
    ///         holder. `signature` is a 65-byte `(r, s, v)`.
    function isValidSignature(bytes32 hash, bytes calldata signature) external view returns (bytes4) {
        if (signature.length == 97) return _deedSignature(hash, signature);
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
        if (holder.code.length > 0) {
            (bool ok, bytes memory result) = holder.staticcall(abi.encodeWithSelector(0x1626ba7e, hash, signature));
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

    /// @notice The recorded WETH spenders of this account, for reads and tests.
    function wethSpenderCount() external view returns (uint256) {
        return _wethSpenders.length;
    }

    function wethSpenderAt(uint256 index) external view returns (address) {
        return _wethSpenders[index];
    }

    function _isApproval(bytes calldata data) private pure returns (bool) {
        if (data.length < 4) return false;
        bytes4 sel = bytes4(data[0:4]);
        return sel == SELECTOR_APPROVE || sel == SELECTOR_INCREASE_ALLOWANCE;
    }

    function _approvalSpender(bytes calldata data) private pure returns (address) {
        if (data.length < 36) return address(0);
        return abi.decode(data[4:36], (address));
    }

    function _trackSpender(address spender) private {
        if (spender == address(0) || _wethSpenderKnown[spender]) return;
        _wethSpenderKnown[spender] = true;
        _wethSpenders.push(spender);
    }

    function _ownerOf(address tokenContract, uint256 tokenId) private view returns (address account) {
        (bool ok, bytes memory result) = tokenContract.staticcall(abi.encodeWithSelector(0x6352211e, tokenId)); // ownerOf(uint256)
        if (ok && result.length >= 32) account = abi.decode(result, (address));
    }
}

interface IBoundDeedAuthority {
    function boundAccount(uint256 id) external view returns (address);
    function implementation() external view returns (address);
    function approvedImplementations(address impl) external view returns (bool);
    function owner() external view returns (address);
    function deedHash() external view returns (bytes32);
    function deedApprovalDigest(bytes32 deedId, uint256 id) external view returns (bytes32);
}

interface IBoundDeedPeer {
    function deedSigner() external view returns (address);
    function deedAuthority() external view returns (address);
}
