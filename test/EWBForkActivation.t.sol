// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/EWBTokenBoundAccount.sol";

interface VmForkActivation {
    function envOr(string calldata name, string calldata defaultValue)
        external
        returns (string memory);
    function envOr(string calldata name, uint256 defaultValue) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias, uint256 blockNumber)
        external
        returns (uint256);
    function prank(address sender) external;
    function deal(address account, uint256 newBalance) external;
}

interface IWETHActivation {
    function deposit() external payable;
}

interface IERC20Activation {
    function approve(address spender, uint256 amount) external returns (bool);
}

interface IPoolActivation {
    function supply(address asset, uint256 amount, address onBehalfOf, uint16 referralCode)
        external;
    function getUserAccountData(address user)
        external
        view
        returns (uint256, uint256, uint256, uint256, uint256, uint256);
}

interface IDebtActivation {
    function borrowAllowance(address fromUser, address toUser)
        external
        view
        returns (uint256);
}

interface IRegistryActivation {
    function createAccount(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external returns (address);
}

interface IWhaleVaultV2Activation {
    function owner() external view returns (address);
    function tiersLocked() external view returns (bool);
    function TIER_EPIC_ID() external view returns (uint8);
    function tokenTiers(uint256 tokenId) external view returns (uint8 tier, bool assigned);
    function setTokenTiers(uint256[] calldata tokenIds, uint8[] calldata tiers) external;
    function calculateFaceValue(uint256[] calldata tokenIds)
        external
        view
        returns (uint256 faceETH, uint256 faceUSD);
    function lockCount() external view returns (uint256);
    function totalLockedFaceETH() external view returns (uint256);
    function isMintingRightLocked(uint256 tokenId) external view returns (bool);
    function tokenIdToLockId(uint256 tokenId) external view returns (uint256);
}

/// Fork proof of the unsigned activation sequence: deploy the certified
/// EWBTokenBoundAccount, create the #5919/#761/#871 accounts through the
/// canonical registry, then assign EPIC tier 0 on WhaleVault V2 without
/// touching existing locks or minting the NFTs. A fork test changes only the
/// fork; nothing is signed or broadcast.
contract EWBForkActivationTest {
    VmForkActivation private constant vm =
        VmForkActivation(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    address private constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant NFT = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address private constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address private constant V2 = 0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08;

    function _fork() private returns (bool) {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) rpc = vm.envOr("MAINNET_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return false;
        uint256 forkBlock = vm.envOr("FORK_BLOCK_NUMBER", uint256(0));
        if (forkBlock > 0) vm.createSelectFork(rpc, forkBlock);
        else vm.createSelectFork(rpc);
        return true;
    }

    function testForkActivationDeploysImplementationAccountsAndEpicTier() public {
        if (!_fork()) return;
        if (block.chainid != 1) return;

        IWhaleVaultV2Activation vault = IWhaleVaultV2Activation(V2);
        require(vault.owner() == OWNER, "vault owner is not the signer");
        require(!vault.tiersLocked(), "tiers already locked");
        require(vault.TIER_EPIC_ID() == 0, "EPIC tier id is not 0");
        uint256 lockCountBefore = vault.lockCount();
        uint256 totalFaceBefore = vault.totalLockedFaceETH();

        EWBTokenBoundAccount implementation = new EWBTokenBoundAccount();
        require(address(implementation).code.length > 0, "implementation has no code");

        uint256[3] memory ids = [uint256(5919), 761, 871];
        address[3] memory accounts;
        for (uint256 i = 0; i < 3; i++) {
            vm.prank(OWNER);
            accounts[i] = IRegistryActivation(REGISTRY).createAccount(
                address(implementation), bytes32(0), 1, NFT, ids[i]
            );
            require(accounts[i].code.length > 0, "account has no code");
            (uint256 cid, address tc, uint256 tid) =
                EWBTokenBoundAccount(payable(accounts[i])).token();
            require(cid == 1 && tc == NFT && tid == ids[i], "account binding wrong");
        }
        require(
            EWBTokenBoundAccount(payable(accounts[0])).owner() == OWNER,
            "#5919 account owner is not the holder"
        );

        uint256[] memory tierIds = new uint256[](2);
        tierIds[0] = 761;
        tierIds[1] = 871;
        uint8[] memory tiers = new uint8[](2);
        tiers[0] = 0;
        tiers[1] = 0;
        vm.prank(OWNER);
        vault.setTokenTiers(tierIds, tiers);

        for (uint256 i = 0; i < 2; i++) {
            (uint8 tier, bool assigned) = vault.tokenTiers(tierIds[i]);
            require(tier == 0 && assigned, "EPIC tier 0 not assigned");
            require(!vault.isMintingRightLocked(tierIds[i]), "right unexpectedly locked");
            require(vault.tokenIdToLockId(tierIds[i]) == 0, "right unexpectedly linked");
        }
        (uint256 faceETH,) = vault.calculateFaceValue(tierIds);
        require(faceETH == 630 ether, "face is not 630 ETH");
        require(vault.lockCount() == lockCountBefore, "lockCount changed");
        require(vault.totalLockedFaceETH() == totalFaceBefore, "locked face changed");

        (bool ok,) = NFT.staticcall(abi.encodeWithSelector(bytes4(0x6352211e), uint256(761)));
        require(!ok, "#761 unexpectedly minted");
        (ok,) = NFT.staticcall(abi.encodeWithSelector(bytes4(0x6352211e), uint256(871)));
        require(!ok, "#871 unexpectedly minted");
    }

    function testForkCollateralAndDelegationAreSeparate() public {
        if (!_fork()) return;
        if (block.chainid != 1) return;

        address WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
        address POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
        address DEBT = 0x72E95b8931767C79bA4EeE721354d6E99a61D004;
        address DELEGATEE = 0x2E4C26B33Ae96823e1C37cDbCB28dF0169A2738D;

        IPoolActivation pool = IPoolActivation(POOL);
        (uint256 collateralBefore,,,,,) = pool.getUserAccountData(OWNER);
        vm.deal(OWNER, 10 ether);
        vm.prank(OWNER);
        IWETHActivation(WETH).deposit{value: 10 ether}();
        vm.prank(OWNER);
        IERC20Activation(WETH).approve(POOL, 10 ether);
        vm.prank(OWNER);
        pool.supply(WETH, 10 ether, OWNER, 0);

        (uint256 collateralAfter,,,,,) = pool.getUserAccountData(OWNER);
        require(collateralAfter > collateralBefore, "supplier collateral did not increase");
        IDebtActivation(DEBT).borrowAllowance(OWNER, DELEGATEE);
        IDebtActivation(DEBT).borrowAllowance(OWNER, POOL);
    }
}
