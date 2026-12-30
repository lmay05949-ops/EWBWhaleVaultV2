// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/// @title EWBMintingRightsAuthority
/// @notice Authority and enforcement record for the unminted rights #761 and
///         #871 (630 ETH stated deed value, 730-day term, controller Ballet,
///         WETH facility, initial draw 20 WETH, #5919 excluded).
///
/// @dev Signing authority: an unminted token has no NFT owner, so the account
///      derived from the ERC-6551 implementation cannot derive a signer from
///      ownerOf. Ballet is the recorded controller and signs for both rights;
///      a bound ERC-6551 account (derived from a deployed implementation that
///      has code) is also accepted through ERC-1271. The account binding is
///      the enforcement point: no implementation with code, no binding.
///      Lock enforcement: bindLock verifies a real WhaleVault lock that holds
///      exactly #761 and #871, is active, carries the 630 ETH face and runs
///      at least 730 days; an internal record alone is refused. The vault's
///      face (stated, 630 ETH) and the live oracle floor are stored apart.
///      Nothing is minted, transferred, signed or deployed here.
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

interface IAuthorityVault {
    function getLock(uint256 lockId)
        external
        view
        returns (
            uint256[] memory tokenIds,
            uint256 faceValueETH,
            uint256 faceValueUSD,
            uint256 lockedAt,
            uint256 expiresAt,
            bool active,
            string memory purpose
        );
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
    uint256 public constant DEED_VALUE_ETH = 630 ether;
    uint256 public constant FACILITY_CAP_WETH = 20 ether;

    address public immutable owner;
    address public immutable implementation;
    address public immutable vault;

    address public recorder;
    uint256 public whaleLockId;
    uint256 public expiresAt;
    uint256 public lockedAt;
    bytes32 public deedHash;
    uint256 public deedValueEth;
    uint256 public oracleFloorEth;
    uint256 public debtWeth;
    uint256 public drawnWeth;
    bool public locked;

    mapping(uint256 => address) public boundAccount;
    mapping(uint256 => bool) public authoritySet;

    event AuthoritySet(uint256 indexed tokenId, address account);
    event DeedLocked(uint256 indexed whaleLockId, bytes32 deedHash, uint256 expiresAt, uint256 deedValueEth);
    event RecorderSet(address recorder);
    event DrawRecorded(uint256 amountWeth, uint256 debtWeth);
    event RepayRecorded(uint256 amountWeth, uint256 debtWeth);
    event Released(uint256 timestamp);

    error NotOwner();
    error Unauthorized();
    error UnknownRight();
    error RightMinted(uint256 tokenId);
    error NoImplementation();
    error NoVault();
    error AccountNotDeployed(uint256 tokenId, address account);
    error AccountBindingMismatch(uint256 tokenId, address account);
    error NotBound(uint256 tokenId);
    error InvalidState();
    error TermTooShort();
    error OracleUnavailable();
    error VaultLockMismatch();
    error FacilityExceeded(uint256 requestedTotal, uint256 cap);
    error ZeroAmount();
    error RepayExceedsDebt(uint256 amount, uint256 debt);
    error DebtOutstanding(uint256 debtWeth);
    error NotMatured(uint256 expiry);

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor(address implementation_, address vault_) {
        if (implementation_ == address(0) || implementation_.code.length == 0) revert NoImplementation();
        if (vault_ == address(0) || vault_.code.length == 0) revert NoVault();
        owner = BALLET;
        implementation = implementation_;
        vault = vault_;
    }

    /// @notice Ballet is the recorded signing controller for the unminted rights.
    function controller() external pure returns (address) {
        return BALLET;
    }

    /// @notice One-time recorder for the drawdown bridge's debt records.
    function setRecorder(address recorder_) external onlyOwner {
        if (recorder_ == address(0) || recorder != address(0)) revert InvalidState();
        recorder = recorder_;
        emit RecorderSet(recorder_);
    }

    /// @notice Bind a right to its functional ERC-6551 account derived from the
    ///         deployed implementation. The implementation must have code and
    ///         the account's token() must name chain 1, the EWB NFT and the id.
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
        boundAccount[tokenId] = account;
        authoritySet[tokenId] = true;
        emit AuthoritySet(tokenId, account);
    }

    /// @notice Verify and adopt an actual WhaleVault lock holding exactly #761
    ///         and #871 (630 ETH face, active, 730 days or more). The vault's
    ///         face and the live oracle floor are recorded separately.
    function bindLock(uint256 whaleLockId_, bytes32 deedHash_) external onlyOwner {
        if (locked || deedHash_ == bytes32(0)) revert InvalidState();
        if (!authoritySet[RIGHT_761] || !authoritySet[RIGHT_871]) revert NotBound(RIGHT_761);
        if (boundAccount[RIGHT_761].code.length == 0) revert AccountNotDeployed(RIGHT_761, boundAccount[RIGHT_761]);
        if (boundAccount[RIGHT_871].code.length == 0) revert AccountNotDeployed(RIGHT_871, boundAccount[RIGHT_871]);
        _requireUnminted(RIGHT_761);
        _requireUnminted(RIGHT_871);
        (uint256[] memory ids, uint256 face,,, uint256 lockExpiry, bool active,) = IAuthorityVault(vault).getLock(
            whaleLockId_
        );
        if (!active || ids.length != 2 || face != DEED_VALUE_ETH) revert VaultLockMismatch();
        bool has761 = ids[0] == RIGHT_761 || ids[1] == RIGHT_761;
        bool has871 = ids[0] == RIGHT_871 || ids[1] == RIGHT_871;
        if (!has761 || !has871) revert VaultLockMismatch();
        if (lockExpiry < block.timestamp + TERM) revert TermTooShort();
        uint256 floorEth = IAuthorityOracle(ORACLE).getFloorPriceETH();
        if (floorEth == 0) revert OracleUnavailable();
        whaleLockId = whaleLockId_;
        deedHash = deedHash_;
        expiresAt = lockExpiry;
        lockedAt = block.timestamp;
        deedValueEth = face;
        oracleFloorEth = floorEth;
        locked = true;
        emit DeedLocked(whaleLockId_, deedHash_, lockExpiry, face);
    }

    /// @notice WETH drawn against the deed, capped at the 20 WETH facility.
    function recordDraw(uint256 amountWeth) external {
        if (msg.sender != owner && msg.sender != recorder) revert Unauthorized();
        if (!locked) revert InvalidState();
        if (amountWeth == 0) revert ZeroAmount();
        if (drawnWeth + amountWeth > FACILITY_CAP_WETH) {
            revert FacilityExceeded(drawnWeth + amountWeth, FACILITY_CAP_WETH);
        }
        drawnWeth += amountWeth;
        debtWeth += amountWeth;
        emit DrawRecorded(amountWeth, debtWeth);
    }

    /// @notice WETH repaid against the debt record.
    function recordRepay(uint256 amountWeth) external {
        if (msg.sender != owner && msg.sender != recorder) revert Unauthorized();
        if (amountWeth == 0) revert ZeroAmount();
        if (amountWeth > debtWeth) revert RepayExceedsDebt(amountWeth, debtWeth);
        debtWeth -= amountWeth;
        emit RepayRecorded(amountWeth, debtWeth);
    }

    /// @notice Release the deed record only after the term and with no debt.
    function release() external onlyOwner {
        if (!locked) revert InvalidState();
        if (debtWeth != 0) revert DebtOutstanding(debtWeth);
        if (block.timestamp < expiresAt) revert NotMatured(expiresAt);
        locked = false;
        emit Released(block.timestamp);
    }

    /// @notice True when the deed is locked, both rights are bound to deployed
    ///         accounts, the lock outlasts minExpiry and the accounts still hold
    ///         code (enforcement across the three contracts).
    function enforced(uint256 minExpiry) external view returns (bool) {
        if (!locked || expiresAt < minExpiry) return false;
        if (!authoritySet[RIGHT_761] || !authoritySet[RIGHT_871]) return false;
        address a761 = boundAccount[RIGHT_761];
        address a871 = boundAccount[RIGHT_871];
        return a761.code.length != 0 && a871.code.length != 0;
    }

    /// @notice Ballet controller or the bound account may sign for a right.
    function verifySigner(uint256 tokenId, bytes32 digest, bytes calldata signature) external view returns (bool) {
        if (tokenId != RIGHT_761 && tokenId != RIGHT_871) return false;
        if (_valid(BALLET, digest, signature)) return true;
        address account = boundAccount[tokenId];
        if (account == address(0) || account == BALLET) return false;
        return _valid(account, digest, signature);
    }

    function _valid(address signer, bytes32 digest, bytes calldata signature) private view returns (bool) {
        if (signer.code.length != 0) {
            try IAuthority1271(signer).isValidSignature(digest, signature) returns (bytes4 magic) {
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
        return ecrecover(digest, v, r, s) == signer;
    }

    function lockState()
        external
        view
        returns (
            uint256 whaleLockId_,
            uint256 expiry,
            uint256 statedValueEth,
            uint256 oracleFloor,
            uint256 debt,
            uint256 drawn,
            bytes32 deed
        )
    {
        return (whaleLockId, expiresAt, deedValueEth, oracleFloorEth, debtWeth, drawnWeth, deedHash);
    }

    function rightStatus(uint256 tokenId) external view returns (address account, bool bound) {
        return (boundAccount[tokenId], authoritySet[tokenId]);
    }

    function _requireUnminted(uint256 tokenId) private view {
        (bool ok,) = NFT.staticcall(abi.encodeWithSignature("ownerOf(uint256)", tokenId));
        if (ok) revert RightMinted(tokenId);
    }
}
