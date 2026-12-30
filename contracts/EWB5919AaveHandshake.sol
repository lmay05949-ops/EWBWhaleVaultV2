// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

interface I5919Account {
    function token() external view returns (uint256, address, uint256);
    function owner() external view returns (address);
}

interface I5919NFT {
    function ownerOf(uint256) external view returns (address);
}

interface I5919Debt {
    function borrowAllowance(address, address) external view returns (uint256);
}

interface I5919Pool {
    function getUserAccountData(address) external view returns (uint256, uint256, uint256, uint256, uint256, uint256);
}

/// @notice Review only. Records consent and reads Aave. No lien, asset movement or borrowing.
/// The account would be the delegatee. The provider would carry Aave debt.
/// A generic account can bypass this record. It does not enforce a spending policy.
contract EWB5919AaveHandshake {
    address public constant ACCOUNT = address(bytes20(hex"f7cb755354d758d15860ead4965da7095bfc6ee9"));
    address public constant IMPLEMENTATION = address(bytes20(hex"21d225a0aadd360d41e79a1d527f5f3348e7d13f"));
    address public constant NFT = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address public constant BALLET = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address public constant POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    address public constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    uint256 public constant FACE_WEI = 315 ether;
    uint256 public constant PROPOSED_WETH = 20 ether;
    address public provider;
    bytes32 public commitment;
    uint256 public expiresAt;
    bool public accepted;
    bool public cancelled;
    event Proposed(
        bytes32 indexed digest, address indexed provider, bytes32 deedHash, bytes32 termsHash, uint256 expiry
    );
    event Accepted(bytes32 indexed digest, address indexed provider);
    event Cancelled(bytes32 indexed digest);

    function bound() public view returns (bool) {
        if (block.chainid != 1 || ACCOUNT.code.length == 0 || IMPLEMENTATION.code.length == 0) return false;
        (uint256 chain, address collection, uint256 id) = I5919Account(ACCOUNT).token();
        return chain == 1 && collection == NFT && id == 5919 && I5919NFT(NFT).ownerOf(id) == BALLET
            && I5919Account(ACCOUNT).owner() == BALLET;
    }

    // One offer per instance. The account must originate the call through its authorised execution path.
    function propose(address lender, bytes32 deedHash, bytes32 termsHash) external {
        require(msg.sender == ACCOUNT && bound(), "binding");
        require(
            provider == address(0) && lender != address(0) && lender != ACCOUNT && lender != BALLET && lender != POOL
                && lender != address(this),
            "provider"
        );
        require(deedHash != 0 && termsHash != 0, "documents");
        provider = lender;
        expiresAt = block.timestamp + 730 days;
        commitment = keccak256(
            abi.encode(
                block.chainid,
                address(this),
                ACCOUNT,
                BALLET,
                lender,
                POOL,
                WETH,
                FACE_WEI,
                PROPOSED_WETH,
                deedHash,
                termsHash,
                expiresAt
            )
        );
        emit Proposed(commitment, lender, deedHash, termsHash, expiresAt);
    }

    function accept(bytes32 expected) external {
        require(
            msg.sender == provider && expected == commitment && !accepted && !cancelled && block.timestamp < expiresAt
                && bound(),
            "consent"
        );
        accepted = true;
        emit Accepted(expected, provider);
    }

    // Cancels this record only. Aave delegation must be revoked separately by the provider.
    function cancel() external {
        require(
            provider != address(0) && !cancelled
                && (msg.sender == provider || msg.sender == BALLET || msg.sender == ACCOUNT),
            "authority"
        );
        cancelled = true;
        emit Cancelled(commitment);
    }

    function activeConsent() external view returns (bool) {
        return accepted && !cancelled && block.timestamp < expiresAt && bound();
    }

    // Live observations only. Base amounts are Aave market units, not WETH.
    // No prediction of post-borrow health, reserve liquidity or execution success.
    function aaveStatus()
        external
        view
        returns (
            address debtToken,
            uint256 allowanceWei,
            uint256 collateralBase,
            uint256 availableBase,
            uint256 healthFactor
        )
    {
        require(provider != address(0) && bound(), "binding");
        // Aave V3 legacy ReserveData ABI: variableDebtTokenAddress is the eleventh static word.
        (bool ok, bytes memory data) = POOL.staticcall(abi.encodeWithSignature("getReserveData(address)", WETH));
        require(ok && data.length >= 352, "reserve");
        assembly { debtToken := mload(add(data, 352)) }
        require(debtToken.code.length != 0, "debt token");
        allowanceWei = I5919Debt(debtToken).borrowAllowance(provider, ACCOUNT);
        (collateralBase,, availableBase,,, healthFactor) = I5919Pool(POOL).getUserAccountData(provider);
    }
}
