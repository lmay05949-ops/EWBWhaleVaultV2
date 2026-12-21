// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

/// @title CircleMintSettlementGate
/// @notice The isolated, read-only gate for the Circle Mint settlement layer:
///         it records an owner-written Circle settlement attestation and reads
///         the live USDC at the settlement address. It mints nothing, moves
///         no USDC, calls no API and no Aave: Circle issuance is a fiat act.
///
/// @dev Immutable, non-proxy; no delegatecall, no selfdestruct, no upgrade,
///      no setter, no third-party beneficiary. It does not touch
///      AtomicErc6551Token, SelectiveLayerPull's state, EWBCreditBridge or the
///      vault; the layer and the bridge are read only. Not compiled or
///      deployed; nothing signed.
contract CircleMintSettlementGate {
    address public constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    uint8 public constant USDC_DECIMALS = 6;

    address public immutable settlement;
    address public immutable layer;
    address public immutable bridge;
    uint256 public immutable maxAttestationUsdc;

    struct Attestation {
        address recipient;
        uint256 amountUsdc;
        uint256 datedAt;
        uint256 recordedAt;
        bytes32 referenceId;
        bool active;
    }

    Attestation public attestation;
    uint256 public attestationCount;

    event AttestationRecorded(
        uint256 indexed index,
        address indexed recipient,
        uint256 amountUsdc,
        uint256 datedAt,
        bytes32 referenceId
    );
    event AttestationRevoked(uint256 indexed index);

    error NotOwner();
    error InvalidAddress();
    error NotAContract(address target);
    error SettlementMismatch(address recipient, address settlement);
    error ZeroAmount();
    error AboveCap(uint256 amountUsdc, uint256 maxAttestationUsdc);
    error NothingRecorded();
    error Unavailable();
    error UnexpectedUsdcDecimals();

    modifier onlyOwner() {
        if (msg.sender != OWNER) revert NotOwner();
        _;
    }

    constructor(
        address settlement_,
        address layer_,
        address bridge_,
        uint256 maxAttestationUsdc_
    ) {
        if (msg.sender != OWNER) revert NotOwner();
        if (settlement_ == address(0) || layer_ == address(0)) revert InvalidAddress();
        if (layer_.code.length == 0) revert NotAContract(layer_);
        if (bridge_ != address(0) && bridge_.code.length == 0) revert NotAContract(bridge_);
        if (maxAttestationUsdc_ == 0) revert InvalidAddress();
        settlement = settlement_;
        layer = layer_;
        bridge = bridge_;
        maxAttestationUsdc = maxAttestationUsdc_;
    }

    // ── The one write: this gate's own record of a stated settlement ────

    function recordAttestation(
        address recipient,
        uint256 amountUsdc,
        uint256 datedAt,
        bytes32 referenceId
    ) external onlyOwner {
        if (recipient != settlement) revert SettlementMismatch(recipient, settlement);
        if (amountUsdc == 0) revert ZeroAmount();
        if (amountUsdc > maxAttestationUsdc) revert AboveCap(amountUsdc, maxAttestationUsdc);
        attestationCount += 1;
        attestation = Attestation(
            recipient, amountUsdc, datedAt, block.timestamp, referenceId, true
        );
        emit AttestationRecorded(attestationCount, recipient, amountUsdc, datedAt, referenceId);
    }

    function revokeAttestation() external onlyOwner {
        if (attestationCount == 0) revert NothingRecorded();
        attestation.active = false;
        emit AttestationRevoked(attestationCount);
    }

    // ── Reads only ──────────────────────────────────────────────────────

    /// @notice The live USDC at the settlement address, 6 decimals, read with
    ///         USDC's own `decimals()` required to answer 6. A failed read
    ///         reverts `Unavailable`, never zero.
    function settledUsdc() public view returns (uint256) {
        (bool ok, bytes memory data) = USDC.staticcall(
            abi.encodeWithSelector(IUSDCGate.decimals.selector)
        );
        if (!ok || data.length < 32 || abi.decode(data, (uint256)) != USDC_DECIMALS) {
            revert Unavailable();
        }
        (ok, data) = USDC.staticcall(
            abi.encodeWithSelector(IUSDCGate.balanceOf.selector, settlement)
        );
        if (!ok || data.length < 32) revert Unavailable();
        return abi.decode(data, (uint256));
    }

    /// @notice True only when an active attestation exists and the live USDC
    ///         at the settlement address covers it. This is a read, not a
    ///         claim of Circle funding.
    function circleSettled() external view returns (bool) {
        if (attestationCount == 0 || !attestation.active) return false;
        return settledUsdc() >= attestation.amountUsdc;
    }

    /// @notice The gate summary for one lock: no USDC outstanding on the
    ///         bridge (when a bridge is set) and the layer's lock confirmed.
    function gatesReady(uint256 lockId) external view returns (bool) {
        if (bridge != address(0)) {
            if (IBridgeGate(bridge).outstandingDebt(lockId) != 0) return false;
        }
        return ILayerGate(layer).lockConfirmed(lockId);
    }
}

interface IUSDCGate {
    function balanceOf(address account) external view returns (uint256);

    function decimals() external view returns (uint8);
}

interface ILayerGate {
    function lockConfirmed(uint256 lockId) external view returns (bool);
}

interface IBridgeGate {
    function outstandingDebt(uint256 lockId) external view returns (uint256);
}
