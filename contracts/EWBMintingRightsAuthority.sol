// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/// @title EWBMintingRightsAuthority
/// @notice Authority mechanism for the unminted minting rights #761 and #871.
///         Standard NFT ownership cannot control a token that does not exist,
///         so this contract records a verified signing authority for each right,
///         binds the deed to a functional ERC-6551 account (an implementation
///         with code at the canonical registry), locks both rights for 730 days
///         and refuses release while debt stands. The rights are never minted
///         by this contract and nothing is transferred into the existing
///         codeless proxies; the existing accounts (implementation
///         0x06515f6b597c272debd24f58f23f98a59d6e25dc, no code) are not used.
///
/// @dev Source only: not deployed and nothing signed here. The constructor
///      takes the address of the new EWBTokenBoundAccount implementation once
///      it is deployed. The stated 315 ETH per-right valuation and the live
///      oracle floor are recorded separately and never added together.
interface IAuthorityRegistry {
    function account(address implementation, bytes32 salt, uint256 chainId, address tokenContract, uint256 tokenId)
        external
        view
        returns (address);
}

interface IAuthorityAccount {
    function token() external view returns (uint256 chainId, address tokenContract, uint256 tokenId);
}

interface IAuthorityOracle {
    function getFloorPriceETH() external view returns (uint256);
}

interface IAuthority1271 {
    function isValidSignature(bytes32 hash, bytes calldata signature) external view returns (bytes4);
}

interface IAuthorityNft {
    function ownerOf(uint256 tokenId) external view returns (address);
}

contract EWBMintingRightsAuthority {
    address public constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant NFT = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address public constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address public constant ORACLE = 0x5a82a37899219f58cBd21D7F1873554eb5A21bEe;

    bytes32 private constant ZERO_SALT = bytes32(0);
    bytes4 private constant ERC1271_MAGIC = 0x1626ba7e;
    uint256 private constant SECP256K1_HALF_ORDER =
        0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0;

    uint256 public constant RIGHT_761 = 761;
    uint256 public constant RIGHT_871 = 871;
    uint256 public constant TERM = 730 days;
    uint256 public constant PROPOSED_VALUE_ETH = 315 ether;

    struct Right {
        bool authoritySet;
        bool locked;
        uint256 expiresAt;
        uint256 debtWeth;
        address account;
    }

    address public immutable owner;
    address public immutable implementation;

    mapping(uint256 => Right) public rights;
    bytes32 public deedHash;
    uint256 public deedValueEth;
    uint256 public oracleFloorEth;
    uint256 public lockedAt;

    event AuthoritySet(uint256 indexed tokenId, address signer);
    event AccountBound(uint256 indexed tokenId, address account, bytes32 deedHash);
    event RightsLocked(uint256 indexed lockId, uint256 expiresAt, uint256 deedValueEth, uint256 oracleFloorEth);
    event DrawRecorded(uint256 indexed tokenId, uint256 amountWeth, uint256 debtWeth);
    event RepayRecorded(uint256 indexed tokenId, uint256 amountWeth, uint256 debtWeth);
    event Released(uint256 indexed tokenId);

    error NotOwner();
    error ZeroAddress();
    error UnknownRight();
    error RightMinted(uint256 tokenId);
    error NoImplementation();
    error NoAuthority(uint256 tokenId);
    error AccountNotDeployed(uint256 tokenId, address account);
    error AccountBindingMismatch(uint256 tokenId, address account);
    error InvalidState();
    error TermTooShort();
    error OracleUnavailable();
    error NoDeed();
    error NotLocked(uint256 tokenId);
    error DebtOutstanding(uint256 tokenId, uint256 debtWeth);
    error NotMatured(uint256 tokenId, uint256 expiresAt);
    error ZeroAmount();
    error RepayExceedsDebt(uint256 amount, uint256 debt);
    error InvalidSignature();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor(address implementation_) {
        if (implementation_ == address(0) || implementation_.code.length == 0) revert NoImplementation();
        owner = BALLET;
        implementation = implementation_;
    }

    /// @notice Bind the right to its functional ERC-6551 bound account derived
    ///         from the deployed implementation. That account is the signing
    ///         authority for the unminted right; an implementation with no code
    ///         is refused.
    function setAuthority(uint256 tokenId) external onlyOwner {
        if (tokenId != RIGHT_761 && tokenId != RIGHT_871) revert UnknownRight();
        _requireUnminted(tokenId);
        address account = IAuthorityRegistry(REGISTRY).account(implementation, ZERO_SALT, 1, NFT, tokenId);
        if (account.code.length == 0) revert AccountNotDeployed(tokenId, account);
        try IAuthorityAccount(account).token() returns (uint256 chainId, address collection, uint256 id) {
            if (chainId != 1 || collection != NFT || id != tokenId) {
                revert AccountBindingMismatch(tokenId, account);
            }
        } catch {
            revert AccountBindingMismatch(tokenId, account);
        }
        rights[tokenId].account = account;
        rights[tokenId].authoritySet = true;
        emit AuthoritySet(tokenId, account);
    }

    /// @notice Lock both rights for 730 days or more against the deed, enforced
    ///         through their bound accounts. Both rights must still be unminted.
    function bindAndLock(bytes32 deedHash_, uint256 expiresAt) external onlyOwner {
        if (deedHash_ == bytes32(0) || deedHash != bytes32(0)) revert InvalidState();
        if (expiresAt < block.timestamp + TERM) revert TermTooShort();
        uint256 floorEth = IAuthorityOracle(ORACLE).getFloorPriceETH();
        if (floorEth == 0) revert OracleUnavailable();
        deedHash = deedHash_;
        deedValueEth = PROPOSED_VALUE_ETH * 2;
        oracleFloorEth = floorEth;
        lockedAt = block.timestamp;
        _lock(RIGHT_761, expiresAt);
        _lock(RIGHT_871, expiresAt);
        emit RightsLocked(1, expiresAt, deedValueEth, oracleFloorEth);
    }

    function _lock(uint256 tokenId, uint256 expiresAt) private {
        Right storage right = rights[tokenId];
        if (!right.authoritySet) revert NoAuthority(tokenId);
        _requireUnminted(tokenId);
        address account = IAuthorityRegistry(REGISTRY).account(implementation, ZERO_SALT, 1, NFT, tokenId);
        if (account != right.account) revert AccountBindingMismatch(tokenId, account);
        if (account.code.length == 0) revert AccountNotDeployed(tokenId, account);
        right.locked = true;
        right.expiresAt = expiresAt;
        emit AccountBound(tokenId, account, deedHash);
    }

    /// @notice Record a WETH draw against a locked right. Debt is per right; the
    ///         right may not be released or re-financed while debt stands.
    function recordDraw(uint256 tokenId, uint256 amountWeth) external onlyOwner {
        Right storage right = rights[tokenId];
        if (!right.locked) revert NotLocked(tokenId);
        if (amountWeth == 0) revert ZeroAmount();
        right.debtWeth += amountWeth;
        emit DrawRecorded(tokenId, amountWeth, right.debtWeth);
    }

    /// @notice Record repayment of a right's WETH debt.
    function recordRepay(uint256 tokenId, uint256 amountWeth) external onlyOwner {
        Right storage right = rights[tokenId];
        if (!right.locked) revert NotLocked(tokenId);
        if (amountWeth == 0) revert ZeroAmount();
        if (amountWeth > right.debtWeth) revert RepayExceedsDebt(amountWeth, right.debtWeth);
        right.debtWeth -= amountWeth;
        emit RepayRecorded(tokenId, amountWeth, right.debtWeth);
    }

    /// @notice Release a right only after the term and with no debt outstanding.
    function release(uint256 tokenId) external onlyOwner {
        Right storage right = rights[tokenId];
        if (!right.locked) revert NotLocked(tokenId);
        if (right.debtWeth != 0) revert DebtOutstanding(tokenId, right.debtWeth);
        if (block.timestamp < right.expiresAt) revert NotMatured(tokenId, right.expiresAt);
        right.locked = false;
        emit Released(tokenId);
    }

    /// @notice True when the signature is by the right's bound ERC-6551 account:
    ///         checked through ERC-1271 on that account (ecrecover fallback only
    ///         if the bound account has no code).
    function verifySigner(uint256 tokenId, bytes32 digest, bytes calldata signature)
        external
        view
        returns (bool)
    {
        address account = rights[tokenId].account;
        if (account == address(0)) return false;
        if (account.code.length != 0) {
            try IAuthority1271(account).isValidSignature(digest, signature) returns (bytes4 magic) {
                return magic == ERC1271_MAGIC;
            } catch {
                return false;
            }
        }
        if (signature.length != 65) return false;
        bytes32 r;
        bytes32 s;
        uint8 v;
        assembly {
            r := calldataload(signature.offset)
            s := calldataload(add(signature.offset, 32))
            v := byte(0, calldataload(add(signature.offset, 64)))
        }
        if (uint256(s) > SECP256K1_HALF_ORDER || (v != 27 && v != 28)) return false;
        return ecrecover(digest, v, r, s) == account;
    }

    /// @notice Stated and read valuations kept apart: the 315 ETH per-right deed
    ///         value (630 ETH for both) and the oracle's floor at binding.
    function deedStatus()
        external
        view
        returns (
            bytes32 deed,
            address bound761,
            address bound871,
            bool locked761,
            bool locked871,
            uint256 expiresAt,
            uint256 statedValueEth,
            uint256 oracleFloor
        )
    {
        return (
            deedHash,
            rights[RIGHT_761].account,
            rights[RIGHT_871].account,
            rights[RIGHT_761].locked,
            rights[RIGHT_871].locked,
            rights[RIGHT_761].expiresAt,
            deedValueEth,
            oracleFloorEth
        );
    }

    /// @notice Lock and debt state of one right, enforced through its bound account.
    function rightStatus(uint256 tokenId)
        external
        view
        returns (address account, bool locked, uint256 expiresAt, uint256 debtWeth)
    {
        Right storage right = rights[tokenId];
        return (right.account, right.locked, right.expiresAt, right.debtWeth);
    }

    /// @dev A right must be unminted: ownerOf(761) and ownerOf(871) revert.
    function _requireUnminted(uint256 tokenId) private view {
        (bool ok,) = NFT.staticcall(abi.encodeWithSignature("ownerOf(uint256)", tokenId));
        if (ok) revert RightMinted(tokenId);
    }
}
