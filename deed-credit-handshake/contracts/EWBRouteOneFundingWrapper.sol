// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import {IDeedWhaleVault, IDeedPool, IDeedAddressesProvider, IDeedPriceOracle} from "./EWBTwoRightDeedBinding.sol";

interface IHandshakePool is IDeedPool {
    function supply(address asset, uint256 amount, address onBehalfOf, uint16 referral) external;
    function borrow(address asset, uint256 amount, uint256 mode, uint16 referral, address onBehalfOf) external;
    function getConfiguration(address asset) external view returns (uint256);
    function getUserEMode(address user) external view returns (uint256);
}
interface IHandshakeDebt {
    function POOL() external view returns (address);
    function UNDERLYING_ASSET_ADDRESS() external view returns (address);
    function borrowAllowance(address from, address to) external view returns (uint256);
    function balanceOf(address account) external view returns (uint256);
}
interface IHandshake1271 {
    function isValidSignature(bytes32 hash, bytes calldata signature) external view returns (bytes4);
}
interface IHandshakeToken {
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
    function transfer(address recipient, uint256 amount) external returns (bool);
}
interface IHandshakeOracle {
    function getFloorPriceETH() external view returns (uint256);
    function getETHUSDPrice() external view returns (uint256);
}

/// @notice UNTESTED Route One prototype; single 10,000 USDC draw. Checks a specific existing lock and
/// accepted documentary evidence, then an eligible Aave
/// position. It neither creates nor enforces a legal charge, nor prevents minting
/// or duplicate pledges outside the checked vault. Not a production authorization.
contract EWBRouteOneFundingWrapper {
    address public constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public immutable WHALE;
    address public constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address public immutable wethProvider;
    uint256 public fundedWeth;
    bytes32 public fundingCommitment;
    uint256 public approvedWeth;
    event FundingAuthorized(bytes32 indexed commitment, uint256 amount);
    event WethFunded(address indexed lender, uint256 amount, bytes32 indexed commitment);
    address public constant NFT = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address public constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address public constant AAVE_PROVIDER = 0x2f39d218133AFaB8F2B819B1066c7E434Ad94E9e;
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address public constant DEBT = 0x72E95b8931767C79bA4EeE721354d6E99a61D004;
    address public constant ORACLE = 0x5a82a37899219f58cBd21D7F1873554eb5A21bEe;
    uint256 public constant RIGHT_A = 636;
    uint256 public constant RIGHT_B = 640;
    uint256 public constant FACE = 630 ether;
    uint256 public constant FACILITY_CAP = 10_000e6;
    uint256 public constant INITIAL_DRAW = 10_000e6;
    uint256 public constant TERM = 730 days;
    uint256 public constant MIN_HF = 1.5e18;
    // Section 6c: the only other USDC delegation Ballet may hold is capped.
    address public constant SECTION_6C_DELEGATEE = 0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D;
    uint256 public constant SECTION_6C_CAP = 855162000;

    bytes32 private constant DOMAIN_TYPEHASH = keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");
    bytes32 private constant AGREEMENT_TYPEHASH = keccak256("PrivateCreditAgreement(address provider,address beneficiary,uint256 facilityCap,uint256 initialDraw,bytes32 deedHash,bytes32 evidenceHash,bytes32 termsHash,uint256 lockId,uint256 expiresAt,uint256 acceptanceDeadline)");
    bytes32 private constant NAME_HASH = keccak256("EWB Route One Funding Agreement");
    bytes32 private constant VERSION_HASH = keccak256("1");
    uint256 private constant SECP256K1_HALF_ORDER = 0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0;
    bytes4 private constant ERC1271_MAGIC = 0x1626ba7e;

    struct Agreement {
        bytes32 deed;
        bytes32 evidence;
        bytes32 terms;
        uint256 idOfLock;
        uint256 expiry;
        uint256 deadline;
    }

    address public immutable provider;
    bytes32 public immutable whaleCodeHash;
    bytes32 public immutable nftCodeHash;

    bytes32 public deedHash;
    bytes32 public evidenceHash;
    bytes32 public termsHash;
    uint256 public acceptanceDeadline;
    uint256 public lockId;
    uint256 public expiresAt;
    bytes32 public acceptedCommitment;
    bool public drawn;
    uint256 public cumulativeDrawn;
    bool public cancelled;
    bool private entered;

    error Unauthorized();
    error Configuration();
    error InvalidSecurity();
    error InvalidState();
    error MissingAllowance();
    error InsufficientCapacity();
    error InvalidSettlement();
    error InvalidTranche();
    error InvalidSignature();
    error OracleUnavailable();
    error Section6cCapExceeded();

    event DeedBound(bytes32 indexed commitment, uint256 indexed lockId, uint256 expiresAt);
    event CreditAccepted(bytes32 indexed commitment, address indexed provider);
    event CreditCancelled(address indexed provider);
    event Settled(bytes32 indexed commitment, address indexed provider, address indexed beneficiary, uint256 amount);

    constructor(address whale_, address wethProvider_, bytes32 whaleHash_, bytes32 nftHash_) {
        if (whale_ == address(0) || wethProvider_ == address(0) || wethProvider_ == address(this)) revert Configuration();
        WHALE = whale_;
        wethProvider = wethProvider_;
        address provider_ = BALLET;
        if (provider_ == address(0) || provider_ == address(this) ||
            whaleHash_ == bytes32(0) || nftHash_ == bytes32(0)) revert Configuration();
        provider = provider_;
        whaleCodeHash = whaleHash_;
        nftCodeHash = nftHash_;
        _configuration();
    }

    function _configuration() private view {
        if (block.chainid != 1 || ORACLE.code.length == 0 || WHALE.code.length == 0 || NFT.code.length == 0 ||
            WHALE.codehash != whaleCodeHash || NFT.codehash != nftCodeHash ||
            POOL.code.length == 0 || USDC.code.length == 0 || DEBT.code.length == 0 ||
            IDeedPool(POOL).ADDRESSES_PROVIDER() != AAVE_PROVIDER ||
            IDeedWhaleVault(WHALE).owner() != BALLET || IDeedWhaleVault(WHALE).paused() ||
            IHandshakeDebt(DEBT).POOL() != POOL ||
            IHandshakeDebt(DEBT).UNDERLYING_ASSET_ADDRESS() != USDC) revert Configuration();
    }

    function _right(uint256 id, uint256 idOfLock) private view {
        (bool ok, bytes memory data) = NFT.staticcall(abi.encodeWithSignature("ownerOf(uint256)", id));
        if (!ok || data.length < 32) revert InvalidSecurity();
        address holder = abi.decode(data, (address));
        if (holder != BALLET) revert InvalidSecurity();
        (uint8 tier, bool assigned) = IDeedWhaleVault(WHALE).tokenTiers(id);
        if (!assigned || tier != 0 || !IDeedWhaleVault(WHALE).isMintingRightLocked(id) ||
            IDeedWhaleVault(WHALE).tokenIdToLockId(id) != idOfLock) revert InvalidSecurity();
    }

    /// @notice The draw is oracle-backed: the EWB oracle must answer a fresh floor
    /// (it reverts when its manual floor or Chainlink feed is stale) and a positive
    /// ETH/USD price, and the floor per right must not exceed its 315 ETH face.
    function _oracle() private view {
        uint256 floorEth = IHandshakeOracle(ORACLE).getFloorPriceETH();
        uint256 ethUsd = IHandshakeOracle(ORACLE).getETHUSDPrice();
        if (floorEth == 0 || ethUsd == 0 || floorEth < (FACE / 2) * 95 / 100 || floorEth > FACE / 2) revert OracleUnavailable();
    }

    function _security(uint256 idOfLock, uint256 expiry) private view {
        _configuration();
        _oracle();
        if (idOfLock == 0 || expiry <= block.timestamp) revert InvalidSecurity();
        _right(RIGHT_A, idOfLock);
        _right(RIGHT_B, idOfLock);
        (uint256[] memory ids, uint256 face,,,uint256 lockExpiry,bool active,) =
            IDeedWhaleVault(WHALE).getLock(idOfLock);
        if (!active || (lockExpiry != 0 && lockExpiry < expiry) || face != FACE || ids.length != 2) revert InvalidSecurity();
        if (!((ids[0] == RIGHT_A && ids[1] == RIGHT_B) ||
              (ids[0] == RIGHT_B && ids[1] == RIGHT_A))) revert InvalidSecurity();
    }

    function domainSeparator() public view returns (bytes32) {
        return keccak256(abi.encode(DOMAIN_TYPEHASH, NAME_HASH, VERSION_HASH, block.chainid, address(this)));
    }

    /// @notice Typed agreement digest for this deployed instance. Terms are a
    /// commitment to privately exchanged documentation, not published plaintext.
    function agreementDigest(Agreement memory a) public view returns (bytes32) {
        bytes32 structHash = keccak256(abi.encode(AGREEMENT_TYPEHASH, provider, BALLET, FACILITY_CAP, INITIAL_DRAW,
            a.deed, a.evidence, a.terms, a.idOfLock, a.expiry, a.deadline));
        return keccak256(abi.encodePacked(hex"1901", domainSeparator(), structHash));
    }

    function commitment() public view returns (bytes32) {
        return agreementDigest(Agreement(deedHash, evidenceHash, termsHash, lockId, expiresAt, acceptanceDeadline));
    }

    /// @notice Ballet's transaction accepts the exact deed and private agreement.
    function bindDeed(Agreement calldata a) external {
        if (msg.sender != BALLET) revert Unauthorized();
        _bind(a);
    }

    /// @notice Single Ballet transaction records the agreement and the provider's
    /// independently authorized typed signature. The credit allowance must already
    /// exist on the USDC debt token. No borrowing happens here.
    function bindAndAcceptAgreement(Agreement calldata a, bytes calldata providerSignature) external {
        if (msg.sender != BALLET) revert Unauthorized();
        _bind(a);
        _acceptSignature(providerSignature);
    }

    function _bind(Agreement calldata a) private {
        if (deedHash != bytes32(0) || cancelled || a.deed == bytes32(0) || a.evidence == bytes32(0) ||
            a.terms == bytes32(0) || a.expiry < block.timestamp + TERM ||
            a.deadline < block.timestamp || a.deadline > a.expiry) revert InvalidState();
        _security(a.idOfLock, a.expiry);
        deedHash = a.deed;
        evidenceHash = a.evidence;
        termsHash = a.terms;
        lockId = a.idOfLock;
        expiresAt = a.expiry;
        acceptanceDeadline = a.deadline;
        emit DeedBound(commitment(), lockId, expiresAt);
    }

    function remainingFacility() public view returns (uint256) {
        return FACILITY_CAP - cumulativeDrawn;
    }

    function _tranche(uint256 amount) private view {
        if (amount == 0 || amount > remainingFacility() ||
            (!drawn && amount != INITIAL_DRAW)) revert InvalidTranche();
    }

    function _credit(uint256 amount) private view returns (uint256 allowance) {
        _tranche(amount);
        allowance = IHandshakeDebt(DEBT).borrowAllowance(provider, address(this));
        // Ballet self-delegation is limited to the exact tranche. External providers
        // may grant up to the unused facility cap.
        if (allowance < amount || allowance > remainingFacility() ||
            (provider == BALLET && allowance != amount)) revert MissingAllowance();
        // Section 6c: any delegation the provider holds to 0x2E4C...2738D must stay
        // within the 855.162 USDC delegatee-only cap.
        if (IHandshakeDebt(DEBT).borrowAllowance(provider, SECTION_6C_DELEGATEE) > SECTION_6C_CAP)
            revert Section6cCapExceeded();
        (uint256 collateral, uint256 debt, uint256 available, uint256 threshold,,uint256 hf) =
            IHandshakePool(POOL).getUserAccountData(provider);
        address oracle = IDeedAddressesProvider(IDeedPool(POOL).ADDRESSES_PROVIDER()).getPriceOracle();
        if (oracle.code.length == 0) revert InsufficientCapacity();
        uint256 price = IDeedPriceOracle(oracle).getAssetPrice(USDC);
        if (price == 0 || collateral == 0 || threshold == 0 || threshold > 10_000 || hf < MIN_HF)
            revert InsufficientCapacity();
        // No E-Mode: the provider must sit in the default (category 0) configuration,
        // and the USDC reserve must be active, not frozen, not paused and borrowing-enabled.
        if (IHandshakePool(POOL).getUserEMode(provider) != 0 || !_reserveBorrowable(USDC))
            revert InsufficientCapacity();
        // No EWB LTV or price-based book coverage gate. Aave capacity and
        // the separately specified projected health factor still apply.
        uint256 drawBase = (amount * price + 999_999) / 1e6;
        if (available < drawBase || collateral * threshold < (debt + drawBase) * 15_000)
            revert InsufficientCapacity();
    }

    function _reserveBorrowable(address asset) private view returns (bool) {
        uint256 c = IHandshakePool(POOL).getConfiguration(asset);
        // Aave V3 ReserveConfiguration bits: 56 active, 57 frozen, 58 borrowing enabled, 60 paused.
        if (((c >> 56) & 1) == 0) return false;
        if (((c >> 57) & 1) == 1) return false;
        if (((c >> 58) & 1) == 0) return false;
        if (((c >> 60) & 1) == 1) return false;
        return true;
    }

    /// @notice A contract provider may call directly if its reviewed authorization
    /// logic permits. No EOA belonging to a contract's admin is substituted.
    function acceptCredit(bytes32 expectedCommitment) external {
        if (msg.sender != provider) revert Unauthorized();
        _accept(expectedCommitment);
    }

    /// @notice Alternative for a provider supporting ERC-1271 (or an EOA).
    /// Ballet submits the provider's signature; no private key is handled here.
    function acceptCreditBySignature(bytes calldata providerSignature) external {
        if (msg.sender != BALLET) revert Unauthorized();
        _acceptSignature(providerSignature);
    }

    function _acceptSignature(bytes calldata signature) private {
        bytes32 digest = commitment();
        if (!_validSignature(digest, signature)) revert InvalidSignature();
        _accept(digest);
    }

    function _validSignature(bytes32 digest, bytes calldata signature) private view returns (bool) {
        if (provider.code.length != 0) {
            try IHandshake1271(provider).isValidSignature(digest, signature) returns (bytes4 magic) {
                return magic == ERC1271_MAGIC;
            } catch { return false; }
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
        return ecrecover(digest, v, r, s) == provider;
    }

    function _accept(bytes32 expectedCommitment) private {
        if (deedHash == bytes32(0) || cancelled || drawn || acceptedCommitment != bytes32(0) ||
            block.timestamp > acceptanceDeadline || expectedCommitment != commitment()) revert InvalidState();
        _security(lockId, expiresAt);
        _credit(INITIAL_DRAW);
        acceptedCommitment = expectedCommitment;
        emit CreditAccepted(expectedCommitment, provider);
    }

    function cancelCredit() external {
        if (msg.sender != provider) revert Unauthorized();
        if (cancelled) revert InvalidState();
        cancelled = true;
        emit CreditCancelled(provider);
    }

    /// @notice Read-only identification of the actual debt-account -> delegatee
    /// -> Pool route. Raw Aave base units, not a committed credit facility.
    function creditSnapshot() external view returns (
        address debtAccount, address delegatee, address lendingPool, address beneficiary,
        uint256 allowance, uint256 availableBorrowsBase, uint256 healthFactor
    ) {
        _configuration();
        (,,availableBorrowsBase,,,healthFactor) = IHandshakePool(POOL).getUserAccountData(provider);
        return (provider, address(this), POOL, BALLET,
            IHandshakeDebt(DEBT).borrowAllowance(provider, address(this)),
            availableBorrowsBase, healthFactor);
    }

    /// @notice Exposes the exact reverting gate to Etherscan Read Contract.
    /// A successful snapshot is not a guaranteed borrow or legal certification.
    /// For a not-yet-bound deed, simulate bindAcceptAndDraw separately by eth_call.
    function drawdownReadiness(uint256 amount) external view returns (
        bool ready, uint256 allowance, bytes memory failure
    ) {
        try this.checkDraw(amount) returns (uint256 approved) {
            return (true, approved, bytes(""));
        } catch (bytes memory reason) {
            return (false, 0, reason);
        }
    }

    /// @notice Snapshot preflight only; not legal or funding certification.
    function checkDraw(uint256 amount) public view returns (uint256 allowance) {
        if (fundedWeth == 0 || deedHash == bytes32(0) || cancelled || acceptedCommitment == bytes32(0) ||
            acceptedCommitment != commitment()) revert InvalidState();
        _security(lockId, expiresAt);
        return _credit(amount);
    }

    /// @notice One Ballet transaction per tranche after binding and provider
    /// acceptance. First tranche exactly 10,000; later tranches flexible within
    /// the signed 20,000 USDC policy cap; this wrapper draws once. Repayment never
    /// replenishes the cap. Provider may revoke allowance or cancel unused credit.
    function borrowAndForward(uint256 amount) external {
        if (msg.sender != BALLET) revert Unauthorized();
        _borrowAndForward(amount);
    }

    /// @notice Initial draw on the exact signed deed and provider agreement,
    /// all in one Ballet transaction. Delegation to this instance must already
    /// exist; no debt or USDC is fabricated. All steps revert together.
    function bindAcceptAndDraw(Agreement calldata a, bytes calldata providerSignature) external {
        if (msg.sender != BALLET) revert Unauthorized();
        if (entered) revert InvalidState();
        _bind(a);
        _acceptSignature(providerSignature);
        _borrowAndForward(INITIAL_DRAW);
    }

    /// @notice Ballet, when it is itself the debt account, accepts its own
    /// deed commitment and draws in one transaction. This is not third-party
    /// lender consent. Exact delegation must already be in place.
    /// @notice Lender authorizes the exact deed digest and WETH principal on-chain.
    /// Private repayment and enforcement terms must be agreed outside this contract.
    function authorizeFunding(bytes32 digest, uint256 amount) external {
        if (msg.sender != wethProvider || fundedWeth != 0 || entered) revert Unauthorized();
        fundingCommitment = digest;
        approvedWeth = amount;
        emit FundingAuthorized(digest, amount);
    }

    /// @notice Atomic initial funding, supply and draw. Requires prior lender
    /// authorization, WETH allowance and Ballet USDC credit delegation.
    function bindAndDrawAsBallet(Agreement calldata a) external {
        if (msg.sender != BALLET || provider != BALLET) revert Unauthorized();
        if (entered || fundedWeth != 0) revert InvalidState();
        _bind(a);
        uint256 amount = approvedWeth;
        bytes32 digest = commitment();
        if (amount == 0 || fundingCommitment != digest) revert InvalidState();
        entered = true;
        fundedWeth = amount;
        uint256 beforeBalance = IHandshakeToken(WETH).balanceOf(address(this));
        if (!IHandshakeToken(WETH).transferFrom(wethProvider, address(this), amount) ||
            IHandshakeToken(WETH).balanceOf(address(this)) != beforeBalance + amount ||
            !IHandshakeToken(WETH).approve(POOL, amount)) revert InvalidSettlement();
        IHandshakePool(POOL).supply(WETH, amount, BALLET, 0);
        if (IHandshakeToken(WETH).balanceOf(address(this)) != beforeBalance ||
            !IHandshakeToken(WETH).approve(POOL, 0)) revert InvalidSettlement();
        emit WethFunded(wethProvider, amount, digest);
        entered = false;
        _accept(digest);
        _borrowAndForward(INITIAL_DRAW);
    }

    function _borrowAndForward(uint256 amount) private {
        if (entered || fundedWeth == 0 || drawn) revert InvalidState();
        uint256 allowanceBefore = checkDraw(amount);
        entered = true;
        drawn = true;
        cumulativeDrawn += amount;
        bytes32 accepted = acceptedCommitment;
        uint256 beforeBalance = IHandshakeToken(USDC).balanceOf(address(this));
        uint256 beforeBallet = IHandshakeToken(USDC).balanceOf(BALLET);
        uint256 beforeDebt = IHandshakeDebt(DEBT).balanceOf(provider);
        IHandshakePool(POOL).borrow(USDC, amount, 2, 0, provider);
        (,,,,,uint256 hfAfter) = IHandshakePool(POOL).getUserAccountData(provider);
        if (hfAfter < MIN_HF) revert InsufficientCapacity();
        if (IHandshakeDebt(DEBT).borrowAllowance(provider, address(this)) != allowanceBefore - amount ||
            IHandshakeDebt(DEBT).balanceOf(provider) <= beforeDebt ||
            IHandshakeToken(USDC).balanceOf(address(this)) != beforeBalance + amount)
            revert InvalidSettlement();
        _security(lockId, expiresAt);
        if (!IHandshakeToken(USDC).transfer(BALLET, amount) ||
            IHandshakeToken(USDC).balanceOf(BALLET) != beforeBallet + amount ||
            IHandshakeToken(USDC).balanceOf(address(this)) != beforeBalance)
            revert InvalidSettlement();
        entered = false;
        emit Settled(accepted, provider, BALLET, amount);
    }
}
