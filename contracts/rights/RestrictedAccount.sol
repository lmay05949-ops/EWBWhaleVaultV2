// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import "./oz/utils/cryptography/SignatureChecker.sol";

interface IAccountRestriction {
    function restricted(address account) external view returns (bool);
}

interface IParentOwner {
    function ownerOf(uint256 id) external view returns (address);
}

/// Dedicated implementation for new accounts only. No signer delegation or ETH lien paths.
contract RestrictedAccount {
    IAccountRestriction public immutable policy;
    uint256 public state;
    error Restricted();
    error Unauthorised();

    // One shared obligation across three accounts. Do not sum the same reference.
    bytes32 public defaultReference;
    uint256 public recoveryRecordedUSDC;
    uint256 public recoveryLimitUSDC;
    event DefaultAttached(bytes32 indexed referenceId, uint256 individualLimit);
    event RecoveryAcknowledged(bytes32 indexed receipt, uint256 usdc);

    function attachDefault(bytes32 ref, uint256 individualLimit) external {
        if (msg.sender != address(policy) || !blocked() || defaultReference != 0 || ref == 0) revert Unauthorised();
        defaultReference = ref;
        recoveryLimitUSDC = individualLimit;
        ++state;
        emit DefaultAttached(ref, individualLimit);
    }

    function acknowledgeRecovery(bytes32 receipt, uint256 amount) external {
        if (msg.sender != address(policy) || !blocked() || defaultReference == 0 || receipt == 0 || amount == 0) revert Unauthorised();
        recoveryRecordedUSDC += amount;
        require(recoveryRecordedUSDC <= recoveryLimitUSDC, "right limit");
        ++state;
        emit RecoveryAcknowledged(receipt, amount);
    }

    constructor() {
        policy = IAccountRestriction(msg.sender);
    }
    receive() external payable {}

    function token() public view returns (uint256, address, uint256) {
        bytes memory footer = new bytes(96);
        assembly { extcodecopy(address(), add(footer, 32), 0x4d, 96) }
        return abi.decode(footer, (uint256, address, uint256));
    }

    function owner() public view returns (address) {
        (uint256 chain, address nft, uint256 id) = token();
        if (chain != block.chainid || nft.code.length == 0) return address(0);
        return IParentOwner(nft).ownerOf(id);
    }

    function blocked() public view returns (bool) {
        return policy.restricted(address(this));
    }

    function isValidSigner(address signer, bytes calldata) external view returns (bytes4) {
        if (blocked() || signer == address(0) || signer == address(this) || signer != owner()) return bytes4(0);
        return this.isValidSigner.selector;
    }

    function isValidSignature(bytes32 digest, bytes calldata signature) external view returns (bytes4) {
        if (blocked()) return 0xffffffff;
        address holder = owner();
        if (holder == address(0) || holder == address(this)) return 0xffffffff;
        return SignatureChecker.isValidSignatureNow(holder, digest, signature) ? bytes4(0x1626ba7e) : bytes4(0xffffffff);
    }

    function execute(address target, uint256 value, bytes calldata data, uint8 operation)
        external
        payable
        returns (bytes memory)
    {
        if (blocked()) revert Restricted();
        if (operation != 0 || msg.sender != owner() || msg.sender == address(this)) revert Unauthorised();
        ++state;
        (bool ok, bytes memory result) = target.call{value: value}(data);
        if (!ok) assembly { revert(add(result, 32), mload(result)) }
        return result;
    }

    function supportsInterface(bytes4 id) external pure returns (bool) {
        return id == 0x01ffc9a7 || id == 0x6faff5f1 || id == 0x51945447 || id == 0x1626ba7e;
    }
}
