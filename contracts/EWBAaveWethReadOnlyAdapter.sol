// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

interface IEWBVariableDebtRead {
    function borrowAllowance(address fromUser, address toUser) external view returns (uint256);
    function balanceOf(address user) external view returns (uint256);
    function UNDERLYING_ASSET_ADDRESS() external view returns (address);
}

/// @notice Monitoring scaffold only. No custody, borrowing, repayment or lien enforcement.
contract EWBAaveWethReadOnlyAdapter {
    address public immutable owner;
    address public constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address public delegator;
    address public variableDebtToken;
    bool public constant borrowingEnabled = false;
    error Unauthorized();
    error InvalidDebtToken();
    error Unconfigured();
    error BorrowingDisabled();
    error WrongChain();
    event ConfigurationChanged(address indexed delegator, address indexed variableDebtToken);

    constructor() {
        if (block.chainid != 1) revert WrongChain();
        owner = msg.sender;
    }

    function configure(address newDelegator, address newDebtToken) external {
        if (msg.sender != owner) revert Unauthorized();
        if (newDebtToken != address(0)) {
            if (newDebtToken.code.length == 0 ||
                IEWBVariableDebtRead(newDebtToken).UNDERLYING_ASSET_ADDRESS() != WETH)
                revert InvalidDebtToken();
        }
        delegator = newDelegator;
        variableDebtToken = newDebtToken;
        emit ConfigurationChanged(newDelegator, newDebtToken);
    }

    /// @dev Token provenance must be independently verified against the official Aave pool.
    /// @dev Allowance is not borrowing capacity or proof of an accepted lien.
    function delegationSnapshot(address delegatee) external view returns (uint256 allowance, uint256 totalDelegatorDebt) {
        if (delegator == address(0) || variableDebtToken == address(0)) revert Unconfigured();
        IEWBVariableDebtRead token = IEWBVariableDebtRead(variableDebtToken);
        return (token.borrowAllowance(delegator, delegatee), token.balanceOf(delegator));
    }

    function borrow(uint256) external pure {
        revert BorrowingDisabled();
    }
}
