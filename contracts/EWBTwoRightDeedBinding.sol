// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

interface IDeedWhaleVault {
    function owner() external view returns (address);
    function paused() external view returns (bool);
    function tokenTiers(uint256 id) external view returns (uint8 tier, bool assigned);
    function tokenIdToLockId(uint256 id) external view returns (uint256);
    function isMintingRightLocked(uint256 id) external view returns (bool);
    function getLock(uint256 id)
        external
        view
        returns (uint256[] memory, uint256, uint256, uint256, uint256, bool, string memory);
}

interface IDeedBorrower {
    function owner() external view returns (address);
    function whaleVault() external view returns (address);
    function paused() external view returns (bool);
}

interface IDeedPool {
    function ADDRESSES_PROVIDER() external view returns (address);
    function getUserAccountData(address user)
        external
        view
        returns (uint256, uint256, uint256, uint256, uint256, uint256);
}

interface IDeedAddressesProvider {
    function getPriceOracle() external view returns (address);
}

interface IDeedPriceOracle {
    function getAssetPrice(address asset) external view returns (uint256);
}

/// @notice Prototype only. A documentary commitment and read-only preflight;
/// not custody, a credit commitment, a legal charge or a drawdown executor.
/// The deployed borrower has immutable onlyOwner access and does not consult
/// this module. No return value authorizes signing a borrow.
contract EWBTwoRightDeedBinding {
    address public constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant MINTING_VAULT = 0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D;
    address public constant WHALE_V1 = 0x7048fDfA11f70B7f4cD08ba5e8F7F299DCb07529;
    address public constant NFT = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address public constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    uint256 public constant RIGHT_A = 761;
    uint256 public constant RIGHT_B = 871;
    uint256 public constant DECLARED_FACE_ETH = 630 ether;
    uint256 public constant FACE_PER_RIGHT_ETH = 315 ether;
    uint256 public constant FACILITY_CAP_WETH = 20 ether;
    uint256 public constant MIN_HEALTH_FACTOR = 2e18;
    uint256 public constant FACILITY_CAP_USDC = 20_000e6;
    uint256 public constant INITIAL_DRAW_USDC = 10_000e6;
    uint256 public constant TERM = 730 days;
    bytes32 public immutable borrowerCodeHash;
    bytes32 public immutable whaleCodeHash;

    bytes32 public deedHash;
    bytes32 public evidenceHash;
    uint256 public lockId;
    uint256 public expiresAt;

    error Configuration();
    error NotBallet();
    error AlreadyBound();
    error MissingEvidence();
    error SecuritySnapshotInvalid();
    error FundingSnapshotInvalid();

    event DeedReferenceRecorded(
        bytes32 indexed deedHash, bytes32 indexed evidenceHash, uint256 indexed lockId, uint256 expiresAt
    );

    constructor(bytes32 borrowerHash_, bytes32 whaleHash_) {
        if (block.chainid != 1 || borrowerHash_ == bytes32(0) || whaleHash_ == bytes32(0)) revert Configuration();
        borrowerCodeHash = borrowerHash_;
        whaleCodeHash = whaleHash_;
        _checkConfiguration();
    }

    function _checkConfiguration() internal view {
        if (
            block.chainid != 1 || MINTING_VAULT.code.length == 0 || WHALE_V1.code.length == 0
                || MINTING_VAULT.codehash != borrowerCodeHash || WHALE_V1.codehash != whaleCodeHash
                || IDeedBorrower(MINTING_VAULT).owner() != BALLET
                || IDeedBorrower(MINTING_VAULT).whaleVault() != WHALE_V1 || IDeedWhaleVault(WHALE_V1).owner() != BALLET
                || IDeedBorrower(MINTING_VAULT).paused() || IDeedWhaleVault(WHALE_V1).paused()
        ) {
            revert Configuration();
        }
    }

    // A specific ERC-721 nonexistent-token response is necessary, but does not
    // prove pool membership, title, mint authority, or absence of other liens.
    function _checkRight(uint256 id, uint256 idOfLock) internal view {
        (bool ok, bytes memory reason) = NFT.staticcall(abi.encodeWithSignature("ownerOf(uint256)", id));
        if (
            ok
                || keccak256(reason)
                    != keccak256(abi.encodeWithSignature("Error(string)", "ERC721: owner query for nonexistent token"))
        ) revert SecuritySnapshotInvalid();
        (uint8 tier, bool assigned) = IDeedWhaleVault(WHALE_V1).tokenTiers(id);
        if (
            !assigned || tier != 0 || !IDeedWhaleVault(WHALE_V1).isMintingRightLocked(id)
                || IDeedWhaleVault(WHALE_V1).tokenIdToLockId(id) != idOfLock
        ) revert SecuritySnapshotInvalid();
    }

    function _checkSecurity(uint256 idOfLock, uint256 requiredExpiry) internal view {
        if (idOfLock == 0) revert SecuritySnapshotInvalid();
        _checkRight(RIGHT_A, idOfLock);
        _checkRight(RIGHT_B, idOfLock);
        (uint256[] memory ids, uint256 faceETH,,, uint256 lockExpiry, bool active,) =
            IDeedWhaleVault(WHALE_V1).getLock(idOfLock);
        if (!active || lockExpiry < requiredExpiry || faceETH != DECLARED_FACE_ETH || ids.length != 2) {
            revert SecuritySnapshotInvalid();
        }
        if (!((ids[0] == RIGHT_A && ids[1] == RIGHT_B) || (ids[0] == RIGHT_B && ids[1] == RIGHT_A))) {
            revert SecuritySnapshotInvalid();
        }
    }

    function _checkInitialFunding() internal view {
        (uint256 collateral, uint256 debt, uint256 available, uint256 threshold,,) =
            IDeedPool(POOL).getUserAccountData(MINTING_VAULT);
        address provider = IDeedPool(POOL).ADDRESSES_PROVIDER();
        address oracle = IDeedAddressesProvider(provider).getPriceOracle();
        uint256 price = IDeedPriceOracle(oracle).getAssetPrice(USDC);
        if (price == 0 || collateral == 0 || threshold == 0 || threshold > 10_000) {
            revert FundingSnapshotInvalid();
        }
        uint256 drawBase = (INITIAL_DRAW_USDC * price + 999_999) / 1e6;
        // Both values use Aave's oracle base units. Projected HF >= 2.0.
        if (available < drawBase || collateral * threshold * 1e18 < (debt + drawBase) * 10_000 * MIN_HEALTH_FACTOR) {
            revert FundingSnapshotInvalid();
        }
    }

    /// @notice Ballet is the sole minting-rights controller, read from the V1
    ///         vault's own owner — never from ERC-721 ownerOf().
    function controller() external pure returns (address) {
        return BALLET;
    }

    /// @notice Validate only an instantaneous snapshot. Does not check
    /// legal enforceability, Aave liquidity, V1's LTV computation, or simulate
    /// the actual owner-only borrow; these remain separate release gates.
    function checkInitialDrawSnapshot(uint256 idOfLock, uint256 requiredExpiry) public view {
        _checkConfiguration();
        if (requiredExpiry <= block.timestamp) revert SecuritySnapshotInvalid();
        _checkSecurity(idOfLock, requiredExpiry);
        _checkInitialFunding();
    }

    /// @notice One Ballet transaction records a reference to an already
    /// executed deed plus evidence package. These hashes are owner assertions;
    /// neither constitutes proof of title nor binds the deployed V1 borrower.
    /// No borrowing, approval, token transfer, or unlocking is performed.
    function bindDeed(bytes32 deedHash_, bytes32 evidenceHash_, uint256 idOfLock) external {
        if (msg.sender != BALLET) revert NotBallet();
        if (deedHash != bytes32(0)) revert AlreadyBound();
        if (deedHash_ == bytes32(0) || evidenceHash_ == bytes32(0)) revert MissingEvidence();
        uint256 end = block.timestamp + TERM;
        checkInitialDrawSnapshot(idOfLock, end);
        deedHash = deedHash_;
        evidenceHash = evidenceHash_;
        lockId = idOfLock;
        expiresAt = end;
        emit DeedReferenceRecorded(deedHash_, evidenceHash_, idOfLock, end);
    }

    /// @notice The existing V1 borrower does not enforce this module's cap.
    /// This flag is deliberately immutable and false until a separately
    /// authorised, audited enforcement route exists.
    function drawdownExecutionSupported() external pure returns (bool) {
        return false;
    }
}
