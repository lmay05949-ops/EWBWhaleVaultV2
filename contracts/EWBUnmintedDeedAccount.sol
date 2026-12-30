// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import {IERC6551Account} from "./EWBTokenBoundAccount.sol";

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

interface IBoundDeedStatus {
    function deedStatus(uint256 tokenId)
        external
        view
        returns (
            address controller_,
            uint256 mintingRight,
            uint256 faceValuePerRight,
            uint256 combinedDeedValue,
            bytes32 deed,
            uint256 lockTerm,
            bool lockActive,
            bool dualApproved,
            uint256 facilityCap,
            bool bound,
            address account,
            uint256 oracleFloor,
            bool financialHold,
            bool certified
        );

    struct BoundPositionView {
        address provider;
        bool positionReadable;
        bool recorderSet;
        address delegationRecipient;
        uint256 actualCollateralBase;
        uint256 debtBase;
        uint256 availableBorrowsBase;
        uint256 healthFactor;
        uint256 outstandingDebtWeth;
        uint256 wethDelegation;
        uint256 wethPrice;
        uint256 calculatedCapacityWeth;
        uint256 authorizedDrawdownWeth;
        uint256 statedDeedValueEth;
        uint256 oracleFloor;
        bool financialHold;
        bool certified;
    }

    function positionStatus() external view returns (BoundPositionView memory);
}

/// @notice Validation only. No asset recovery or execution. Never fund these accounts.
/// The certified general-purpose account implementation remains a separate deployment.
contract EWBUnmintedDeedAccount is IERC6551Account {
    bytes4 private constant MAGIC_ERC1271 = 0x1626ba7e;
    error NotOwner();
    uint256 public override state;
    receive() external payable override {}

    function token() public view override returns (uint256 chainId, address collection, uint256 id) {
        bytes memory footer = new bytes(96);
        assembly { extcodecopy(address(), add(footer, 32), 77, 96) }
        return abi.decode(footer, (uint256, address, uint256));
    }

    // The role has no generic signing privilege. Context must identify the deed.
    function isValidSigner(address who, bytes calldata context) external view override returns (bytes4) {
        if (
            msg.sender != deedAuthority || who == address(0) || who != deedSigner || who.code.length != 0
                || deedSignerRevoked || context.length != 32 || _unmintedRight() == 0
        ) return bytes4(0);
        try IBoundDeedAuthority(deedAuthority).deedApprovalDigest(bytes32(context), _unmintedRight()) returns (
            bytes32 digest
        ) {
            if (digest != bytes32(0)) return IERC6551Account.isValidSigner.selector;
        } catch {}
        return bytes4(0);
    }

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
        ++state;
        emit DeedRoleConfigured(id, authority, validationKey);
    }

    function revokeDeedRole() external {
        if (msg.sender != DEED_ADMIN && msg.sender != deedSigner) revert NotOwner();
        if (deedAuthority == address(0) || deedSignerRevoked) revert InvalidDeedRole();
        deedSignerRevoked = true;
        ++state;
        emit DeedRoleRevoked(deedSigner);
    }

    /// @notice Read-only account status: this right's deed and lock state from
    ///         the pinned authority, with the deed's stated face and the oracle
    ///         floor kept apart from Aave's actual collateral, debt and
    ///         available credit. No execution or withdrawal permission is added.
    function status()
        external
        view
        returns (
            address controller_,
            uint256 mintingRight,
            uint256 faceValuePerRight,
            uint256 combinedDeedValue,
            bytes32 deedHash_,
            uint256 lockTerm,
            bool lockActive,
            bool dualApproved,
            uint256 facilityCapWeth,
            uint256 outstandingDebtWeth,
            uint256 availableCreditWeth,
            uint256 actualCollateralBase,
            uint256 oracleFloorEth,
            bool positionReadable,
            bool financialHold,
            bool certified
        )
    {
        (uint256 chain, address collection, uint256 id) = token();
        if (chain != 1 || collection != DEED_NFT) return (
            address(0), 0, 0, 0, bytes32(0), 0, false, false, 0, 0, 0, 0, 0, false, true, false
        );
        address authority = deedAuthority;
        if (authority == address(0)) return (
            address(0), id, 0, 0, bytes32(0), 0, false, false, 0, 0, 0, 0, 0, false, true, false
        );
        try IBoundDeedStatus(authority).deedStatus(id) returns (
            address c,
            uint256 right,
            uint256 face,
            uint256 combined,
            bytes32 deed,
            uint256 term,
            bool active,
            bool approved,
            uint256 cap,
            bool,
            address,
            uint256 floorEth,
            bool hold,
            bool cert
        ) {
            controller_ = c;
            mintingRight = right;
            faceValuePerRight = face;
            combinedDeedValue = combined;
            deedHash_ = deed;
            lockTerm = term;
            lockActive = active;
            dualApproved = approved;
            facilityCapWeth = cap;
            oracleFloorEth = floorEth;
            financialHold = hold;
            certified = cert;
        } catch {
            return (address(0), id, 0, 0, bytes32(0), 0, false, false, 0, 0, 0, 0, 0, false, true, false);
        }
        try IBoundDeedStatus(authority).positionStatus() returns (IBoundDeedStatus.BoundPositionView memory p) {
            actualCollateralBase = p.actualCollateralBase;
            outstandingDebtWeth = p.outstandingDebtWeth;
            availableCreditWeth = p.authorizedDrawdownWeth;
            positionReadable = p.positionReadable;
            financialHold = p.financialHold && financialHold;
            certified = p.certified && certified;
        } catch {}
    }

    /// The envelope is deedId || r || s || v. Only the pinned authority can
    /// consume it, and only for its own domain-separated approval digest.
    function isValidSignature(bytes32 digest, bytes calldata sig) external view returns (bytes4) {
        if (sig.length != 97) return bytes4(0);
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
}
