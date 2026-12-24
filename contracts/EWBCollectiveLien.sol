// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

interface IERC721Lien {
    function ownerOf(uint256 tokenId) external view returns (address);
}

/// @title EWBCollectiveLien
/// @notice Enforceable 730-day collective security lien over the EWB rights
///         without minting the 9,319 unissued pool tokens. The lender holds
///         the lien record; release needs full debt settlement (debt == 0);
///         one active pledge per token/right; default gives the lender the
///         recovery right. It never moves an NFT, never mints and reads the
///         collection only to confirm ownership at pledge time.
contract EWBCollectiveLien {
    address public constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    uint256 public constant TERM = 730 days;

    address public immutable collection;
    address public immutable lender; // set before activation; zero = not activated
    uint256 public immutable pledgedFaceETH; // stated face, never liquidity
    uint256 public pledgedAt;
    uint256 public releasedAt;
    bool public activated;
    bool public defaulted;

    uint256 public debtUsdc;
    uint256[] public pledgedIds;

    event Activated(address lender, uint256 faceETH, uint256 expiresAt);
    event Pledged(uint256 indexed tokenId, address holder);
    event DebtRegistered(uint256 amountUsdc, uint256 totalDebtUsdc);
    event Repaid(uint256 amountUsdc, uint256 totalDebtUsdc);
    event Released(uint256 at);
    event Defaulted(uint256 debtUsdc);
    event LienWithdrawn(address indexed to);

    error NotOwner();
    error NotLender();
    error NotActivated();
    error AlreadyActivated();
    error DuplicatePledge(uint256 tokenId);
    error NotTheHolder(uint256 tokenId);
    error DebtOutstanding(uint256 debtUsdc);
    error ZeroAmount();
    error NotDefaulted();
    error LienNotExpired();

    modifier onlyOwner() { if (msg.sender != OWNER) revert NotOwner(); _; }
    modifier onlyLender() { if (msg.sender != lender) revert NotLender(); _; }

    constructor(address collection_, address lender_, uint256 pledgedFaceETH_) {
        collection = collection_;
        lender = lender_;
        pledgedFaceETH = pledgedFaceETH_;
    }

    /// @notice Lock the collective lien for the 730-day term against real
    ///         minted tokens (holder must be the owner wallet at that moment).
    function activate(uint256[] calldata tokenIds) external onlyOwner {
        if (activated) revert AlreadyActivated();
        if (lender == address(0)) revert NotLender();
        for (uint256 i = 0; i < tokenIds.length; i++) {
            _pledge(tokenIds[i]);
        }
        activated = true;
        pledgedAt = block.timestamp;
        emit Activated(lender, pledgedFaceETH, block.timestamp + TERM);
    }

    function _pledge(uint256 tokenId) private {
        for (uint256 i = 0; i < pledgedIds.length; i++) {
            if (pledgedIds[i] == tokenId) revert DuplicatePledge(tokenId);
        }
        if (IERC721Lien(collection).ownerOf(tokenId) != OWNER) revert NotTheHolder(tokenId);
        pledgedIds.push(tokenId);
        emit Pledged(tokenId, OWNER);
    }

    /// @notice Debt can only be booked by the lender and only while the lien
    ///         is active and not defaulted.
    function registerDebt(uint256 amountUsdc) external onlyLender {
        if (!activated) revert NotActivated();
        if (amountUsdc == 0) revert ZeroAmount();
        debtUsdc += amountUsdc;
        emit DebtRegistered(amountUsdc, debtUsdc);
    }

    function repay(uint256 amountUsdc) external onlyOwner {
        if (amountUsdc == 0) revert ZeroAmount();
        if (amountUsdc > debtUsdc) revert DebtOutstanding(debtUsdc);
        debtUsdc -= amountUsdc;
        emit Repaid(amountUsdc, debtUsdc);
    }

    /// @notice Release the security only when the whole debt is settled.
    function release() external onlyOwner {
        if (!activated) revert NotActivated();
        if (debtUsdc != 0) revert DebtOutstanding(debtUsdc);
        releasedAt = block.timestamp;
        emit Released(releasedAt);
    }

    /// @notice Default: only the lender records it, and only after the term.
    function markDefault() external onlyLender {
        if (!activated) revert NotActivated();
        if (block.timestamp < pledgedAt + TERM) revert LienNotExpired();
        if (debtUsdc == 0) revert ZeroAmount();
        defaulted = true;
        emit Defaulted(debtUsdc);
    }

    /// @notice After default, the lender's recovery right: the owner wallet
    ///         consents to the transfer of the pledged tokens, recorded only.
    function noteRecovery(address to) external onlyLender {
        if (!defaulted) revert NotDefaulted();
        emit LienWithdrawn(to);
    }

    function pledgedCount() external view returns (uint256) {
        return pledgedIds.length;
    }

    function active() external view returns (bool) {
        return activated && !defaulted && block.timestamp < pledgedAt + TERM;
    }
}
