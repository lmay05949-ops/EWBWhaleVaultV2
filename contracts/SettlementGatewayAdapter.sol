// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

/// @title SettlementGatewayAdapter
/// @notice One read-only settlement gateway for an off-chain rail: an OTC desk,
///         an institutional exchange or a private-credit facility. It records an
///         owner-written proof of a settlement and answers `railSettled(ref)`.
///         Immutable, non-proxy, no delegatecall, no selfdestruct, no setter,
///         no funds moved, no mint, no redemption. Nothing here names a rail
///         as settled until the owner records the proof, and no proof is
///         invented.
///
/// @dev The gateway is a read, not a claim: `railSettled(ref)` is true only
///      while an active proof exists, its `datedAt` is not in the future and
///      not older than `maxAge`. A revoked or stale proof reads false — never
///      true and never a revert in that check. `CircleMintSettlementGate`
///      stays one optional implementation beside this one; neither is
///      hard-coded into ForkUsdcGorilla.
contract SettlementGatewayAdapter {
    address public constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;

    address public immutable rail;
    uint256 public immutable maxAge;

    struct Proof {
        uint256 amountUsdc;
        uint256 datedAt;
        uint256 recordedAt;
        bool active;
    }

    mapping(bytes32 => Proof) private _proofs;
    uint256 public proofCount;
    bytes32 public lastRef;

    event ProofRecorded(bytes32 indexed ref, uint256 amountUsdc, uint256 datedAt);
    event ProofRevoked(bytes32 indexed ref);

    error NotOwner();
    error InvalidAddress();
    error ZeroRef();
    error ZeroAmount();

    modifier onlyOwner() {
        if (msg.sender != OWNER) revert NotOwner();
        _;
    }

    constructor(address rail_, uint256 maxAge_) {
        if (rail_ == address(0)) revert InvalidAddress();
        if (maxAge_ == 0) revert InvalidAddress();
        rail = rail_;
        maxAge = maxAge_;
    }

    /// @notice Record one owner-stated settlement proof for a rail reference.
    function recordProof(bytes32 ref, uint256 amountUsdc, uint256 datedAt)
        external
        onlyOwner
    {
        if (ref == bytes32(0)) revert ZeroRef();
        if (amountUsdc == 0) revert ZeroAmount();
        proofCount += 1;
        lastRef = ref;
        _proofs[ref] = Proof(amountUsdc, datedAt, block.timestamp, true);
        emit ProofRecorded(ref, amountUsdc, datedAt);
    }

    function revokeProof(bytes32 ref) external onlyOwner {
        if (ref == bytes32(0)) revert ZeroRef();
        _proofs[ref].active = false;
        emit ProofRevoked(ref);
    }

    /// @notice The rail's own identifier for the settlement, as read.
    function settlementRef() external view returns (bytes32) {
        return lastRef;
    }

    /// @notice True only while an active proof exists and its date is inside
    ///         the window; a revoked or stale proof reads false.
    function railSettled(bytes32 ref) external view returns (bool) {
        Proof memory p = _proofs[ref];
        if (!p.active || p.amountUsdc == 0) return false;
        if (p.datedAt == 0 || block.timestamp < p.datedAt) return false;
        if (block.timestamp - p.datedAt > maxAge) return false;
        return true;
    }

    /// @notice The proof as read, with its recorded date and window.
    function proofOf(bytes32 ref)
        external
        view
        returns (uint256 amountUsdc, uint256 datedAt, uint256 recordedAt, bool active)
    {
        Proof memory p = _proofs[ref];
        return (p.amountUsdc, p.datedAt, p.recordedAt, p.active);
    }
}
