// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import "./RestrictedAccount.sol";
import "./oz/token/ERC721/ERC721.sol";
import "./oz/security/ReentrancyGuard.sol";
import "../EWBFloorOracleFresh.sol";

interface ICanonicalAccounts {
    function createAccount(address, bytes32, uint256, address, uint256) external returns (address);
}

/// This interface must be implemented and enforced at the actual collection.
/// A separate owner-controlled flag contract is deliberately not accepted.
interface IEnforcingCollection is IParentOwner {
    function encumber(uint256 id, uint256 certificate, address facility) external;
    function encumbrance(uint256 id) external view returns (address issuer, uint256 certificate, address facility);
    function releaseRight(uint256 id, uint256 certificate) external;
}

interface IFinalFacility {
    // Must bind the issuer, certificate and settlement currency and account for all fees.
    function terms(address issuer, uint256 id)
        external
        view
        returns (address escrow, address currency, bool permanentlyClosed, uint256 due);
}

/// Single-use prototype. No borrowing, liquidation or control over parent NFTs.
contract ThreeRightEscrow is ERC721, ReentrancyGuard, IAccountRestriction {
    address public constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    IEnforcingCollection public constant COLLECTION = IEnforcingCollection(0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4);
    ICanonicalAccounts constant REGISTRY = ICanonicalAccounts(0x000000006551c19487814612e58FE06813775758);
    address constant FEED = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419;
    address constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    uint256 public constant CERT = 1;
    uint256 public constant FACE = 652 ether;
    uint256 public constant TERM = 730 days;
    address public immutable implementation;
    EWBFloorOracleFresh public immutable oracle;
    IFinalFacility public immutable facility;
    address public immutable custody;
    uint256 public lockedAt;
    uint256 public expiresAt;
    bool public active;
    address public certificateAccount;
    mapping(uint256 => address) public accountOf;
    mapping(address => bool) public override restricted;
    event CollectiveLocked(
        uint256 indexed certificate,
        address indexed beneficiary,
        uint256 face,
        uint256 expiry,
        address certificateAccount
    );
    event Released(uint256 indexed certificate);

    constructor(EWBFloorOracleFresh o, IFinalFacility f, address escrow)
        ERC721("EWB Three Rights Certificate", "EWB3")
    {
        require(block.chainid == 1 && o.ethUsdFeed() == FEED, "network/feed");
        require(
            address(f).code.length > 0 && escrow.code.length > 0 && escrow != BALLET && escrow != address(this),
            "facility"
        );
        implementation = address(new RestrictedAccount());
        oracle = o;
        facility = f;
        custody = escrow;
    }

    function ids() public pure returns (uint256[3] memory) {
        return [uint256(9332), 9246, 8949];
    }

    function _status() private view returns (bool closed, uint256 due) {
        (address escrow, address currency, bool finalised, uint256 debt) = facility.terms(address(this), CERT);
        require(escrow == custody && currency == USDC, "wrong facility");
        return (finalised, debt);
    }

    function _bind(address nft, uint256 id) private returns (address a) {
        a = REGISTRY.createAccount(implementation, bytes32(0), 1, nft, id);
        RestrictedAccount acct = RestrictedAccount(payable(a));
        (uint256 chain, address tokenContract, uint256 tokenId) = acct.token();
        require(
            chain == 1 && tokenContract == nft && tokenId == id && address(acct.policy()) == address(this), "binding"
        );
        require(acct.state() == 0, "used account");
    }

    function lockAndMint() external nonReentrant {
        require(msg.sender == BALLET && lockedAt == 0, "owner or used");
        (bool closed, uint256 due) = _status();
        require(!closed && due == 0, "facility not ready");
        uint256[3] memory list = ids();
        lockedAt = block.timestamp;
        expiresAt = lockedAt + TERM;
        for (uint256 i; i < 3; i++) {
            uint256 id = list[i];
            require(COLLECTION.ownerOf(id) == BALLET, "parent owner");
            address a = _bind(address(COLLECTION), id);
            accountOf[id] = a;
            restricted[a] = true;
        }
        active = true;
        for (uint256 i; i < 3; i++) {
            COLLECTION.encumber(list[i], CERT, address(facility));
        }
        require(confirmed(), "uncertified");
        certificateAccount = _bind(address(this), CERT);
        restricted[certificateAccount] = true;
        _safeMint(BALLET, CERT);
        require(ownerOf(CERT) == BALLET && confirmed(), "mint postcondition");
        emit CollectiveLocked(CERT, BALLET, FACE, expiresAt, certificateAccount);
    }

    function rightsEnforcementVerified() public view returns (bool) {
        if (!active) return false;
        uint256[3] memory list = ids();
        for (uint256 i; i < 3; i++) {
            uint256 id = list[i];
            if (!restricted[accountOf[id]] || COLLECTION.ownerOf(id) != BALLET) return false;
            (address issuer, uint256 claim, address ledger) = COLLECTION.encumbrance(id);
            if (issuer != address(this) || claim != CERT || ledger != address(facility)) return false;
        }
        return true;
    }

    // Failed reads revert in checks and therefore stop issuance and outgoing transfer.
    function confirmed() public view returns (bool) {
        if (!rightsEnforcementVerified() || block.timestamp >= expiresAt) return false;
        (bool closed,) = _status();
        return !closed && oracle.getTierFloorETH(0) == 315 ether && oracle.getTierFloorETH(1) == 22 ether
            && oracle.getETHUSDPrice() > 0;
    }

    function _beforeTokenTransfer(address from, address to, uint256 first, uint256 count) internal override {
        super._beforeTokenTransfer(from, to, first, count);
        if (from == address(0) || to == address(0)) return;
        // Standard approvals cannot bypass destination and certification checks.
        if (from == BALLET && to == custody) {
            require(confirmed(), "not eligible");
            return;
        }
        require(from == custody && to == BALLET, "restricted destination");
    }

    function release() external nonReentrant {
        require(
            msg.sender == BALLET && active && ownerOf(CERT) == BALLET && block.timestamp >= expiresAt, "term or custody"
        );
        _settled();
        require(rightsEnforcementVerified(), "rights mismatch");
        // Retire in place so the certificate account never loses its controlling NFT.
        _approve(address(0), CERT);
        uint256[3] memory list = ids();
        for (uint256 i; i < 3; i++) {
            COLLECTION.releaseRight(list[i], CERT);
        }
        for (uint256 i; i < 3; i++) {
            (address issuer, uint256 claim, address ledger) = COLLECTION.encumbrance(list[i]);
            require(
                issuer == address(0) && claim == 0 && ledger == address(0) && COLLECTION.ownerOf(list[i]) == BALLET,
                "release mismatch"
            );
            restricted[accountOf[list[i]]] = false;
        }
        _settled();
        restricted[certificateAccount] = false;
        active = false;
        emit Released(CERT);
    }

    function _settled() private view {
        (bool closed, uint256 due) = _status();
        require(closed && due == 0, "unsettled");
    }
}
