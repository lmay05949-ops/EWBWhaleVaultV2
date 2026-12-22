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
    // All amounts are six-decimal USDC. Provider must bind each response to issuer and certificate.
    function defaultStatus(address issuer, uint256 id)
        external
        view
        returns (bytes32 ref, uint256 maturity, bool inDefault, bool writtenOff);
    function recoveryProof(address issuer, uint256 id, bytes32 receipt)
        external
        view
        returns (bytes32 ref, uint256 tokenId, address recipient, uint256 amount, uint256 priorDue, uint256 cumulative);
    function settlementVerified(address issuer, uint256 id) external view returns (bool);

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

    // One deed schedule for the fixed three IDs. A digest identifies the document, not its validity.
    bytes32 public deedDigest;
    uint256 public defaultPriceUSD18;
    event DeedBound(bytes32 indexed digest);

    function faceFor(uint256 id) public pure returns (uint256) {
        if (id == 9332 || id == 9246) return 315 ether;
        require(id == 8949, "outside deed");
        return 22 ether;
    }

    function _price() internal view returns (uint256) {
        require(oracle.chainlinkMaxAge() <= 1 hours, "feed age policy");
        return oracle.getETHUSDPrice();
    }

    // USDC base units, downward rounding. A lower price narrows the cumulative allowance.
    function _faceLimit(uint256 id, uint256 price) internal pure returns (uint256) {
        return faceFor(id) * price / 1e30;
    }

    function _allocate(bytes32 ref, uint256 debt) internal {
        uint256 price = _price();
        defaultPriceUSD18 = price;
        uint256 total;
        uint256[3] memory list = ids();
        for (uint256 i; i < 3; i++) {
            uint256 limit = _faceLimit(list[i], price);
            if (limit > rightLimits[i]) limit = rightLimits[i];
            total += limit;
            RestrictedAccount(payable(accountOf[list[i]])).attachDefault(ref, limit);
        }
        defaultClaim = debt < total ? debt : total;
    }

    function _checkCurrentLimit(uint256 tokenId, uint256 amount, uint256 cumulative) internal view {
        uint256 price = _price();
        RestrictedAccount account = RestrictedAccount(payable(accountOf[tokenId]));
        require(
            account.recoveryRecordedUSDC() + amount <= _faceLimit(tokenId, price) && cumulative <= FACE * price / 1e30,
            "deed ceiling"
        );
    }

    uint256 public maturity;
    uint256 public agreedLimit;
    uint256[3] public rightLimits;
    bytes32 public defaultReference;
    uint256 public defaultClaim;
    uint256 public recovered;
    uint256 public lastDue;
    mapping(bytes32 => bool) public seen;
    event TermsBound(uint256 maturity, uint256[3] limits);
    event DefaultRecorded(bytes32 indexed ref, uint256 due);
    event RecoveryRecorded(bytes32 indexed receipt, uint256 indexed tokenId, uint256 amount, uint256 remaining);

    // Before any draw, Ballet fixes the latest payment date and aggregate collection limits.
    function bindTerms(uint256 dueAt, uint256[3] calldata limits) external nonReentrant {
        require(msg.sender == BALLET && active && ownerOf(CERT) == BALLET && maturity == 0, "terms");
        require(block.timestamp < dueAt && dueAt <= expiresAt && confirmed(), "maturity");
        (, uint256 due) = _status();
        require(due == 0, "already drawn");
        for (uint256 i; i < 3; i++) {
            require(limits[i] > 0, "limit");
            agreedLimit += limits[i];
        }
        maturity = dueAt;
        rightLimits = limits;
        emit TermsBound(dueAt, limits);
    }

    function recordDefault() external nonReentrant {
        require(msg.sender == address(facility) && active && ownerOf(CERT) == custody, "facility only");
        require(defaultReference == 0 && maturity != 0 && block.timestamp > maturity, "not overdue or recorded");
        (bool closed, uint256 due) = _status();
        (bytes32 ref, uint256 date, bool flagged, bool loss) = facility.defaultStatus(address(this), CERT);
        require(!closed && due > 0 && ref != 0 && date == maturity && flagged && !loss, "default evidence");
        require(rightsEnforcementVerified(), "rights mismatch");
        defaultReference = ref;
        lastDue = due;
        _allocate(ref, due);
        emit DefaultRecorded(ref, due);
    }

    // Recognise completed proceeds only. No sale, token allowance, payout or ETH seizure.
    function recordRecovery(bytes32 receipt) external nonReentrant {
        require(msg.sender == address(facility) && active && defaultReference != 0, "no default");
        require(receipt != 0 && !seen[receipt], "receipt");
        require(rightsEnforcementVerified(), "rights mismatch");
        (bytes32 ref, uint256 tokenId, address recipient, uint256 amount, uint256 prior, uint256 cumulative) =
            facility.recoveryProof(address(this), CERT, receipt);
        require(ref == defaultReference && recipient == BALLET && accountOf[tokenId] != address(0), "scope");
        (, uint256 due) = _status();
        require(
            amount > 0 && prior <= lastDue && prior == due + amount && cumulative == recovered + amount
                && cumulative <= defaultClaim,
            "claim limit"
        );
        (,,, bool loss) = facility.defaultStatus(address(this), CERT);
        require(!loss, "write-off");
        _checkCurrentLimit(tokenId, amount, cumulative);
        lastDue = due;
        seen[receipt] = true;
        recovered = cumulative;
        RestrictedAccount(payable(accountOf[tokenId])).acknowledgeRecovery(receipt, amount);
        emit RecoveryRecorded(receipt, tokenId, amount, due);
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

    enum RightCheck { Clear, OwnerUnavailable, WrongOwner, RecordUnavailable, AlreadyClaimed }
    error RightBlocked(uint256 id, RightCheck reason);

    /// Clear means readable and unclaimed only. The collection must still enforce the lock.
    function checkRights() public view returns (RightCheck[3] memory checks) {
        uint256[3] memory list = ids();
        for (uint256 i; i < 3; ++i) checks[i] = _checkRight(list[i]);
    }

    function _checkRight(uint256 id) private view returns (RightCheck) {
        (bool ok, bytes memory data) = address(COLLECTION).staticcall(abi.encodeCall(IParentOwner.ownerOf, (id)));
        if (!ok || data.length != 32) return RightCheck.OwnerUnavailable;
        if (abi.decode(data, (uint256)) != uint160(BALLET)) return RightCheck.WrongOwner;
        (ok, data) = address(COLLECTION).staticcall(abi.encodeCall(IEnforcingCollection.encumbrance, (id)));
        if (!ok || data.length != 96) return RightCheck.RecordUnavailable;
        (uint256 issuer, uint256 claim, uint256 ledger) = abi.decode(data, (uint256, uint256, uint256));
        if ((issuer | claim | ledger) != 0) return RightCheck.AlreadyClaimed;
        return RightCheck.Clear;
    }

    function lockAndMint(bytes32 digest) external nonReentrant {
        require(digest != 0, "missing deed");
        deedDigest = digest;
        emit DeedBound(digest);
        require(msg.sender == BALLET && lockedAt == 0, "owner or used");
        (bool closed, uint256 due) = _status();
        require(!closed && due == 0, "facility not ready");
        uint256[3] memory list = ids();
        RightCheck[3] memory checks = checkRights();
        for (uint256 i; i < 3; ++i) {
            if (checks[i] != RightCheck.Clear) revert RightBlocked(list[i], checks[i]);
        }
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
        if (
            defaultReference != 0 || (maturity != 0 && block.timestamp >= maturity) || !rightsEnforcementVerified()
                || block.timestamp >= expiresAt
        ) return false;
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
            require(maturity != 0, "terms missing");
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
        (,,, bool loss) = facility.defaultStatus(address(this), CERT);
        require(!loss && facility.settlementVerified(address(this), CERT), "not paid");
    }
}
