// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

interface IEWBCommitment {
    function registerPledge(bytes32 rightsHash) external;

    function verifyAaveDelegation(address delegator, uint256 amount)
        external
        view
        returns (bool);

    function acceptCreditCommitment(
        uint256 limit,
        uint256 expiry,
        bytes calldata lenderSignature
    ) external;

    function verifySettlement(uint256 amount) external view returns (bool);

    function availableCredit() external view returns (uint256);

    function drawdown(uint256 amount) external;
}

interface ICommitmentUSDC {
    function balanceOf(address account) external view returns (uint256);

    function allowance(address owner, address spender)
        external
        view
        returns (uint256);

    function transfer(address to, uint256 amount) external returns (bool);

    function transferFrom(
        address from,
        address to,
        uint256 amount
    ) external returns (bool);
}

interface ICommitmentDebtToken {
    function borrowAllowance(address fromUser, address toUser)
        external
        view
        returns (uint256);
}

/// @title EWBMasterCommitment
/// @notice Automated EWB-Circle-Aave credit gate for the collective EWB
///         ecosystem. No paper valuation is used: the credit limit comes from
///         a lender-signed commitment, the lien and royalty/revenue assignment
///         are agreed by that same signature, Circle API authentication is an
///         attestor signature, and 1:1 USDC settlement is verified on chain.
/// @dev Prototype only. Not deployed. All amounts are USDC base units (6
///      decimals). Drawdown pays only the fixed BENEFICIARY (Ballet wallet).
///      The contract never takes custody of NFTs, deeds or trademarks.
contract EWBMasterCommitment is IEWBCommitment {
    address public constant USDC =
        0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address public constant USDC_DEBT =
        0x72E95b8931767C79bA4EeE721354d6E99a61D004;
    address public constant BENEFICIARY =
        0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    uint256 public constant MAX_LIMIT = 1_000_000e6;

    bytes32 public constant DOMAIN_TYPEHASH = keccak256(
        "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"
    );
    bytes32 public constant COMMITMENT_TYPEHASH = keccak256(
        "CreditCommitment(bytes32 rightsHash,bytes32 royaltyHash,uint256 limit,uint256 expiry,uint256 nonce)"
    );
    bytes32 public constant CIRCLE_AUTH_TYPEHASH = keccak256(
        "CircleAuthentication(bytes32 rightsHash,bytes32 royaltyHash,uint256 amount,bytes32 authRef,uint256 expiry,uint256 nonce)"
    );

    address public immutable lender;
    address public immutable funder;
    address public immutable aaveDelegator;
    address public immutable circleAttestor;
    bytes32 public immutable DOMAIN_SEPARATOR;

    bytes32 public rightsHash;
    bytes32 public royaltyHash;
    bytes32 public insuranceHash;
    uint256 public insuranceExpiry;

    bool public accepted;
    bool public suspended;
    uint256 public approvedLimit;
    uint256 public commitmentExpiry;
    uint256 public commitmentNonce;

    bytes32 public circleAuthRef;
    uint256 public circleAuthAmount;
    uint256 public circleAuthExpiry;
    uint256 public circleAuthNonce;

    uint256 public outstanding;
    uint256 private _entered = 1;

    event PledgeRegistered(bytes32 indexed rightsHash, address indexed by);
    event RoyaltyAssigned(bytes32 indexed royaltyHash, address indexed by);
    event InsuranceRecorded(bytes32 indexed insuranceHash, uint256 expiry);
    event CreditCommitmentAccepted(
        uint256 limit,
        uint256 expiry,
        bytes32 rightsHash,
        bytes32 royaltyHash
    );
    event CircleAuthenticated(
        uint256 amount,
        bytes32 indexed authRef,
        uint256 expiry
    );
    event ReserveFunded(address indexed from, uint256 amount);
    event Drawdown(uint256 amount, uint256 outstanding);
    event Repaid(uint256 amount, uint256 outstanding);
    event SuspendedSet(bool suspended);

    modifier onlyBeneficiary() {
        require(msg.sender == BENEFICIARY, "only beneficiary");
        _;
    }

    modifier onlyFunder() {
        require(msg.sender == funder, "only funder");
        _;
    }

    modifier guard() {
        require(_entered == 1, "reentrancy");
        _entered = 2;
        _;
        _entered = 1;
    }

    constructor(
        address lender_,
        address funder_,
        address aaveDelegator_,
        address circleAttestor_
    ) {
        require(block.chainid == 1, "chain");
        require(
            lender_ != address(0) &&
                funder_ != address(0) &&
                lender_ != BENEFICIARY &&
                funder_ != BENEFICIARY &&
                circleAttestor_ != address(0),
            "configuration"
        );
        lender = lender_;
        funder = funder_;
        aaveDelegator = aaveDelegator_;
        circleAttestor = circleAttestor_;
        DOMAIN_SEPARATOR = keccak256(
            abi.encode(
                DOMAIN_TYPEHASH,
                keccak256("EWB Master Commitment"),
                keccak256("1"),
                block.chainid,
                address(this)
            )
        );
    }

    // ── Security: collective lien, royalty/revenue assignment, insurance ──

    /// @notice Record the all-inclusive collective ecosystem lien hash. The
    ///         lender's credit commitment signature binds this hash, so both
    ///         sides agree the pledged rights.
    function registerPledge(bytes32 rightsHash_) external onlyBeneficiary {
        require(rightsHash_ != bytes32(0), "zero rights");
        require(!accepted, "already accepted");
        rightsHash = rightsHash_;
        emit PledgeRegistered(rightsHash_, msg.sender);
    }

    /// @notice Record the royalty and revenue assignment covering the whole
    ///         ecosystem. It is bound into the lender commitment signature.
    function registerRoyaltyAssignment(bytes32 royaltyHash_)
        external
        onlyBeneficiary
    {
        require(royaltyHash_ != bytes32(0), "zero royalty");
        require(!accepted, "already accepted");
        royaltyHash = royaltyHash_;
        emit RoyaltyAssigned(royaltyHash_, msg.sender);
    }

    /// @notice Record that insurance is in place for the pledged ecosystem.
    function registerInsurance(bytes32 insuranceHash_, uint256 expiry)
        external
        onlyBeneficiary
    {
        require(insuranceHash_ != bytes32(0), "zero insurance");
        require(expiry > block.timestamp, "insurance expiry");
        insuranceHash = insuranceHash_;
        insuranceExpiry = expiry;
        emit InsuranceRecorded(insuranceHash_, expiry);
    }

    // ── Credit commitment ─────────────────────────────────────────────────

    function commitmentDigest(uint256 limit, uint256 expiry)
        public
        view
        returns (bytes32)
    {
        bytes32 structHash = keccak256(
            abi.encode(
                COMMITMENT_TYPEHASH,
                rightsHash,
                royaltyHash,
                limit,
                expiry,
                commitmentNonce
            )
        );
        return keccak256(
            abi.encodePacked(hex"1901", DOMAIN_SEPARATOR, structHash)
        );
    }

    /// @notice Activate the lender's signed commitment. Permissionless: anyone
    ///         may submit the valid lender signature; underwriting is automated
    ///         by the signature over the registered rights hashes.
    function acceptCreditCommitment(
        uint256 limit,
        uint256 expiry,
        bytes calldata lenderSignature
    ) external override guard {
        require(rightsHash != bytes32(0), "lien missing");
        require(royaltyHash != bytes32(0), "royalty missing");
        require(limit != 0 && limit <= MAX_LIMIT, "limit");
        require(limit >= outstanding, "limit below debt");
        require(expiry > block.timestamp, "expiry");
        require(!suspended, "suspended");
        address signer = _recover(
            commitmentDigest(limit, expiry),
            lenderSignature
        );
        require(signer == lender, "lender signature");
        approvedLimit = limit;
        commitmentExpiry = expiry;
        accepted = true;
        commitmentNonce += 1;
        emit CreditCommitmentAccepted(limit, expiry, rightsHash, royaltyHash);
    }

    // ── Circle API authentication (attestor signature, no manual gate) ────

    function circleAuthDigest(
        uint256 amount,
        bytes32 authRef,
        uint256 expiry
    ) public view returns (bytes32) {
        bytes32 structHash = keccak256(
            abi.encode(
                CIRCLE_AUTH_TYPEHASH,
                rightsHash,
                royaltyHash,
                amount,
                authRef,
                expiry,
                circleAuthNonce
            )
        );
        return keccak256(
            abi.encodePacked(hex"1901", DOMAIN_SEPARATOR, structHash)
        );
    }

    /// @notice Submit the Circle API attestor's signature for a settlement
    ///         amount. Anyone may submit it; no owner action is required.
    function submitCircleAuthentication(
        uint256 amount,
        bytes32 authRef,
        uint256 expiry,
        bytes calldata attestorSignature
    ) external guard {
        require(rightsHash != bytes32(0) && royaltyHash != bytes32(0), "rights");
        require(amount != 0 && authRef != bytes32(0), "circle auth");
        require(expiry > block.timestamp, "circle expiry");
        address signer = _recover(
            circleAuthDigest(amount, authRef, expiry),
            attestorSignature
        );
        require(signer == circleAttestor, "circle signature");
        circleAuthAmount = amount;
        circleAuthRef = authRef;
        circleAuthExpiry = expiry;
        circleAuthNonce += 1;
        emit CircleAuthenticated(amount, authRef, expiry);
    }

    // ── Aave delegation verification ──────────────────────────────────────

    function verifyAaveDelegation(address delegator, uint256 amount)
        public
        view
        override
        returns (bool)
    {
        if (delegator == address(0) || amount == 0) return false;
        try ICommitmentDebtToken(USDC_DEBT).borrowAllowance(
            delegator,
            address(this)
        ) returns (uint256 allowance) {
            return allowance >= amount;
        } catch {
            return false;
        }
    }

    // ── Escrow reserve and settlement ─────────────────────────────────────

    /// @notice Move 1:1 USDC reserve into the contract escrow.
    function fundReserve(uint256 amount) external onlyFunder guard {
        require(amount != 0, "zero reserve");
        require(
            ICommitmentUSDC(USDC).transferFrom(
                funder,
                address(this),
                amount
            ),
            "reserve transfer"
        );
        emit ReserveFunded(funder, amount);
    }

    function escrowBalance() external view returns (uint256) {
        return ICommitmentUSDC(USDC).balanceOf(address(this));
    }

    function _settlementCapacity() internal view returns (uint256) {
        uint256 escrow = ICommitmentUSDC(USDC).balanceOf(address(this));
        uint256 funderBal = ICommitmentUSDC(USDC).balanceOf(funder);
        uint256 funderAllowance = ICommitmentUSDC(USDC).allowance(
            funder,
            address(this)
        );
        uint256 direct = funderBal < funderAllowance
            ? funderBal
            : funderAllowance;
        return escrow + direct;
    }

    function verifySettlement(uint256 amount)
        public
        view
        override
        returns (bool)
    {
        return amount != 0 && _settlementCapacity() >= amount;
    }

    function _insuranceActive() internal view returns (bool) {
        return
            insuranceHash != bytes32(0) && block.timestamp <= insuranceExpiry;
    }

    function _circleAuthActive() internal view returns (bool) {
        return
            circleAuthRef != bytes32(0) &&
            block.timestamp <= circleAuthExpiry &&
            circleAuthAmount != 0;
    }

    // ── Automated gate ────────────────────────────────────────────────────

    /// @notice All gate conditions are read from chain state; no manual switch.
    ///         Returns the six checks plus the combined open result.
    function gateStatus(uint256 amount)
        public
        view
        returns (
            bool lien,
            bool royalty,
            bool credit,
            bool circleAuth,
            bool reserve,
            bool insurance,
            bool open
        )
    {
        lien = rightsHash != bytes32(0);
        royalty = royaltyHash != bytes32(0);
        credit =
            accepted &&
            block.timestamp <= commitmentExpiry &&
            outstanding <= approvedLimit &&
            approvedLimit - outstanding >= amount;
        if (aaveDelegator != address(0)) {
            credit = credit && verifyAaveDelegation(aaveDelegator, amount);
        }
        circleAuth =
            circleAuthRef != bytes32(0) &&
            block.timestamp <= circleAuthExpiry &&
            circleAuthAmount >= amount;
        reserve = amount != 0 && _settlementCapacity() >= amount;
        insurance = _insuranceActive();
        open =
            amount != 0 &&
            lien &&
            royalty &&
            credit &&
            circleAuth &&
            reserve &&
            insurance;
    }

    function availableCredit() public view override returns (uint256) {
        if (
            !accepted ||
            suspended ||
            block.timestamp > commitmentExpiry ||
            !_insuranceActive() ||
            !_circleAuthActive() ||
            outstanding > approvedLimit
        ) return 0;
        uint256 headroom = approvedLimit - outstanding;
        uint256 cap = _settlementCapacity();
        if (circleAuthAmount < cap) cap = circleAuthAmount;
        if (aaveDelegator != address(0)) {
            uint256 aaveAllowance = _aaveAllowance();
            if (aaveAllowance < cap) cap = aaveAllowance;
        }
        return headroom < cap ? headroom : cap;
    }

    function _aaveAllowance() internal view returns (uint256) {
        try ICommitmentDebtToken(USDC_DEBT).borrowAllowance(
            aaveDelegator,
            address(this)
        ) returns (uint256 allowance) {
            return allowance;
        } catch {
            return 0;
        }
    }

    // ── Drawdown and repayment ────────────────────────────────────────────

    /// @notice Single-signature drawdown by the Ballet wallet. Reverts unless
    ///         every gate condition passes for this amount. USDC is sent only
    ///         to BENEFICIARY.
    function drawdown(uint256 amount) external override onlyBeneficiary guard {
        (
            bool lien,
            bool royalty,
            bool credit,
            bool circleAuth,
            bool reserve,
            bool insurance,
            bool open
        ) = gateStatus(amount);
        require(open, "gate closed");
        require(amount <= availableCredit(), "above available credit");
        outstanding += amount;

        uint256 fromEscrow = ICommitmentUSDC(USDC).balanceOf(address(this));
        if (fromEscrow > amount) fromEscrow = amount;
        if (fromEscrow != 0) {
            require(
                ICommitmentUSDC(USDC).transfer(BENEFICIARY, fromEscrow),
                "escrow transfer"
            );
        }
        uint256 remaining = amount - fromEscrow;
        if (remaining != 0) {
            require(
                ICommitmentUSDC(USDC).transferFrom(
                    funder,
                    BENEFICIARY,
                    remaining
                ),
                "settlement transfer"
            );
        }
        emit Drawdown(amount, outstanding);
    }

    /// @notice Revolving repayment. Only the Ballet wallet may repay; the USDC
    ///         returns to the funder, restoring available credit on chain.
    function repay(uint256 amount) external onlyBeneficiary guard {
        require(amount != 0 && amount <= outstanding, "repay amount");
        outstanding -= amount;
        require(
            ICommitmentUSDC(USDC).transferFrom(msg.sender, funder, amount),
            "repay transfer"
        );
        emit Repaid(amount, outstanding);
    }

    function setSuspended(bool paused) external onlyBeneficiary {
        suspended = paused;
        emit SuspendedSet(paused);
    }

    // ── Signature recovery ────────────────────────────────────────────────

    function _recover(bytes32 digest, bytes calldata signature)
        internal
        pure
        returns (address)
    {
        require(signature.length == 65, "signature length");
        bytes32 r;
        bytes32 s;
        uint8 v;
        assembly {
            r := calldataload(signature.offset)
            s := calldataload(add(signature.offset, 32))
            v := byte(0, calldataload(add(signature.offset, 64)))
        }
        require(v == 27 || v == 28, "signature v");
        require(
            uint256(s) <=
                0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0,
            "signature s"
        );
        address signer = ecrecover(digest, v, r, s);
        require(signer != address(0), "signature zero");
        return signer;
    }
}
