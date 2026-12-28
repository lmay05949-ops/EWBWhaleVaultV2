// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/EWBTokenBoundAccount.sol";

interface VmForkLien {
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

interface IERC6551RegistryLien {
    function account(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external view returns (address);

    function createAccount(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external returns (address);
}

interface IERC721OwnerLien {
    function ownerOf(uint256 tokenId) external view returns (address);
}

interface IWETH9Lien {
    function deposit() external payable;
    function withdraw(uint256 amount) external;
    function approve(address spender, uint256 amount) external returns (bool);
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
    function allowance(address owner, address spender) external view returns (uint256);
}

/// Mainnet-fork regression tests for the ERC-6551 account lien boundary.
/// Each test forks Mainnet, deploys this repository's EWBTokenBoundAccount as
/// the implementation, opens the account for token 636 through the genuine
/// canonical registry and uses the genuine WETH contract. All tests return
/// (pass) when FORK_RPC_URL and MAINNET_RPC_URL are empty. Nothing is signed or
/// broadcast: a fork test changes only the fork.
contract EWBLienSafetyForkTest {
    VmForkLien private constant vm = VmForkLien(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    address private constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address private constant NFT = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address private constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    uint256 private constant TOKEN_ID = 636;
    uint256 private constant LIEN = 22 ether;

    address private constant SPENDER = address(0x5FE9DE2);
    address private constant CONTROLLER = address(0xC0172011);
    address private constant LENDER = address(0x1E4DE);
    address private constant SIGNER = address(0x5169E2);

    function _fork() private returns (bool) {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) rpc = vm.envOr("MAINNET_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return false;
        uint256 forkBlock = vm.envOr("FORK_BLOCK_NUMBER", uint256(0));
        if (forkBlock > 0) vm.createSelectFork(rpc, forkBlock);
        else vm.createSelectFork(rpc);
        return true;
    }

    /// @dev Opens a fresh account for token 636 with the genuine registry and
    ///      the genuine WETH, and deposits `ethAmount` of the account's ETH as
    ///      WETH through the account's own execute.
    function _setup(uint256 ethAmount)
        private
        returns (EWBTokenBoundAccount account, address holder)
    {
        holder = IERC721OwnerLien(NFT).ownerOf(TOKEN_ID);
        require(holder != address(0), "token 636 has no holder on the fork");
        EWBTokenBoundAccount implementation = new EWBTokenBoundAccount();
        address created = IERC6551RegistryLien(REGISTRY).createAccount(
            address(implementation), bytes32(0), 1, NFT, TOKEN_ID
        );
        require(created.code.length != 0, "account has no code on the fork");
        account = EWBTokenBoundAccount(payable(created));
        require(account.owner() == holder, "account owner is not the holder");
        vm.deal(created, ethAmount);
        vm.prank(holder);
        account.execute(
            WETH, ethAmount, abi.encodeWithSelector(IWETH9Lien.deposit.selector), 0
        );
        require(
            IWETH9Lien(WETH).balanceOf(created) == ethAmount, "WETH not deposited into the account"
        );
    }

    function _callAccount(EWBTokenBoundAccount account, bytes memory data)
        private
        returns (bool ok, bytes4 selector)
    {
        bytes memory ret;
        (ok, ret) = address(account).call(data);
        if (ret.length >= 4) selector = bytes4(ret);
    }

    /// 1. Token-bound ownership mechanism: the account is bound to token 636
    ///    through the genuine registry and the genuine collection, its owner is
    ///    the token holder, only the holder or a named signer may execute, and
    ///    a named signer becomes a valid signer.
    function testForkTokenBoundOwnershipMechanism() public {
        if (!_fork()) return;
        require(block.chainid == 1, "fork is not Ethereum Mainnet");
        (EWBTokenBoundAccount account, address holder) = _setup(1 ether);

        (uint256 chainId, address tokenContract, uint256 tokenId) = account.token();
        require(chainId == 1, "wrong chain binding");
        require(tokenContract == NFT, "wrong token contract binding");
        require(tokenId == TOKEN_ID, "wrong token id binding");
        require(account.owner() == holder, "account owner is not the holder");
        require(
            account.isValidSigner(holder, "") == bytes4(0x523e3260),
            "holder is not a valid ERC-6551 signer"
        );
        require(
            account.isValidSigner(address(0xBEEF), "") == bytes4(0),
            "a stranger is accepted as a signer"
        );

        (bool ok, bytes4 selector) = _callAccount(
            account,
            abi.encodeWithSelector(
                EWBTokenBoundAccount.execute.selector, address(0x1234), uint256(0), bytes(""), 0
            )
        );
        require(!ok && selector == EWBTokenBoundAccount.NotOwner.selector, "a stranger could execute");

        vm.prank(holder);
        account.setSigner(SIGNER);
        require(
            account.isValidSigner(SIGNER, "") == bytes4(0x523e3260),
            "the named signer is not valid"
        );
    }

    /// 2. Direct withdrawal below the WETH lien: execute cannot take the
    ///    account's WETH below the lien amount.
    function testForkDirectWithdrawalBelowLienReverts() public {
        if (!_fork()) return;
        (EWBTokenBoundAccount account, address holder) = _setup(LIEN + 5 ether);

        vm.prank(holder);
        account.setLien(CONTROLLER, uint128(LIEN));
        require(account.lienWETH() == LIEN, "lien not set");

        vm.prank(holder);
        (bool ok, bytes4 selector) = _callAccount(
            account,
            abi.encodeWithSelector(
                EWBTokenBoundAccount.execute.selector,
                WETH,
                uint256(0),
                abi.encodeWithSelector(IWETH9Lien.withdraw.selector, uint256(6 ether)),
                0
            )
        );
        require(
            !ok && selector == EWBTokenBoundAccount.LienProtected.selector,
            "withdrawal below the lien was allowed"
        );
        require(
            IWETH9Lien(WETH).balanceOf(address(account)) == LIEN + 5 ether,
            "WETH moved on the reverted withdrawal"
        );

        // Withdrawing exactly down to the lien is allowed.
        vm.prank(holder);
        account.execute(
            WETH, 0, abi.encodeWithSelector(IWETH9Lien.withdraw.selector, uint256(5 ether)), 0
        );
        require(IWETH9Lien(WETH).balanceOf(address(account)) == LIEN, "WETH not at the lien");
    }

    /// 3. Existing WETH allowance bypass: an allowance granted before the lien
    ///    is tracked, setLien refuses while it is live, and after it is revoked
    ///    the lien can be set.
    function testForkExistingWethAllowanceBlocked() public {
        if (!_fork()) return;
        (EWBTokenBoundAccount account, address holder) = _setup(LIEN + 5 ether);

        vm.prank(holder);
        account.execute(
            WETH,
            0,
            abi.encodeWithSelector(
                IWETH9Lien.approve.selector, SPENDER, type(uint256).max
            ),
            0
        );
        require(
            IWETH9Lien(WETH).allowance(address(account), SPENDER) == type(uint256).max,
            "allowance not granted"
        );
        require(account.wethSpenderCount() == 1, "spender not tracked");
        require(account.wethSpenderAt(0) == SPENDER, "wrong spender tracked");

        vm.prank(holder);
        (bool ok, bytes4 selector) = _callAccount(
            account,
            abi.encodeWithSelector(
                EWBTokenBoundAccount.setLien.selector, CONTROLLER, uint128(LIEN)
            )
        );
        require(
            !ok && selector == EWBTokenBoundAccount.WethAllowanceActive.selector,
            "setLien accepted an outstanding allowance"
        );
        require(account.lienWETH() == 0, "lien set despite the allowance");

        vm.prank(holder);
        account.execute(
            WETH, 0, abi.encodeWithSelector(IWETH9Lien.approve.selector, SPENDER, uint256(0)), 0
        );
        vm.prank(holder);
        account.setLien(CONTROLLER, uint128(LIEN));
        require(account.lienWETH() == LIEN, "lien not set after revoke");
        require(
            IWETH9Lien(WETH).allowance(address(account), SPENDER) == 0,
            "allowance not zero after revoke"
        );
    }

    /// 4. New WETH allowance bypass: while the lien is set, execute refuses any
    ///    new WETH approval; after the lien is released the approval succeeds.
    function testForkNewWethAllowanceDuringLienReverts() public {
        if (!_fork()) return;
        (EWBTokenBoundAccount account, address holder) = _setup(LIEN + 5 ether);

        vm.prank(holder);
        account.setLien(CONTROLLER, uint128(LIEN));

        vm.prank(holder);
        (bool ok, bytes4 selector) = _callAccount(
            account,
            abi.encodeWithSelector(
                EWBTokenBoundAccount.execute.selector,
                WETH,
                uint256(0),
                abi.encodeWithSelector(IWETH9Lien.approve.selector, SPENDER, uint256(1 ether)),
                0
            )
        );
        require(
            !ok && selector == EWBTokenBoundAccount.WethAllowanceLocked.selector,
            "an allowance was granted while the lien was set"
        );
        require(
            IWETH9Lien(WETH).allowance(address(account), SPENDER) == 0,
            "allowance changed on the reverted call"
        );

        vm.prank(CONTROLLER);
        account.releaseLien();
        vm.prank(holder);
        account.execute(
            WETH,
            0,
            abi.encodeWithSelector(IWETH9Lien.approve.selector, SPENDER, uint256(1 ether)),
            0
        );
        require(
            IWETH9Lien(WETH).allowance(address(account), SPENDER) == 1 ether,
            "approval failed after the lien was released"
        );
        require(account.wethSpenderCount() == 1, "spender not tracked after approval");
    }

    /// 5. Lender recovery limited to the lien amount: claimLien may move at
    ///    most the lien — in WETH taken or ETH sent — no more.
    function testForkLenderRecoveryLimitedToLien() public {
        if (!_fork()) return;

        // More ETH than the lien cannot be sent by value.
        {
            (EWBTokenBoundAccount account, address holder) = _setup(LIEN + 5 ether);
            vm.prank(holder);
            account.setLien(CONTROLLER, uint128(LIEN));
            vm.deal(address(account), LIEN + 1 ether);

            vm.prank(CONTROLLER);
            (bool ok, bytes4 selector) = _callAccount(
                account,
                abi.encodeWithSelector(
                    EWBTokenBoundAccount.claimLien.selector, LENDER, LIEN + 1 ether, bytes("")
                )
            );
            require(
                !ok && selector == EWBTokenBoundAccount.AboveLien.selector,
                "claimLien sent more ETH than the lien"
            );
            require(account.lienWETH() == LIEN, "lien changed on the reverted claim");

            vm.prank(CONTROLLER);
            account.claimLien(LENDER, LIEN, bytes(""));
            require(LENDER.balance == LIEN, "lender did not receive exactly the lien");
            require(account.lienWETH() == 0, "lien not cleared by the claim");
        }

        // More WETH than the lien cannot be transferred out.
        {
            (EWBTokenBoundAccount account, address holder) = _setup(LIEN + 5 ether);
            vm.prank(holder);
            account.setLien(CONTROLLER, uint128(LIEN));

            vm.prank(CONTROLLER);
            (bool ok, bytes4 selector) = _callAccount(
                account,
                abi.encodeWithSelector(
                    EWBTokenBoundAccount.claimLien.selector,
                    WETH,
                    uint256(0),
                    abi.encodeWithSelector(
                        IWETH9Lien.transfer.selector, LENDER, LIEN + 1 ether
                    )
                )
            );
            require(
                !ok && selector == EWBTokenBoundAccount.AboveLien.selector,
                "claimLien moved more WETH than the lien"
            );
            require(
                IWETH9Lien(WETH).balanceOf(address(account)) == LIEN + 5 ether,
                "WETH moved on the reverted claim"
            );

            vm.prank(CONTROLLER);
            account.claimLien(
                WETH,
                0,
                abi.encodeWithSelector(IWETH9Lien.transfer.selector, LENDER, LIEN)
            );
            require(
                IWETH9Lien(WETH).balanceOf(LENDER) == LIEN, "lender did not receive the lien WETH"
            );
            require(
                IWETH9Lien(WETH).balanceOf(address(account)) == 5 ether,
                "account did not keep its excess WETH"
            );
            require(account.lienWETH() == 0, "lien not cleared by the WETH claim");
        }
    }

    function testForkOnlyControllerCanRecoverOrReleaseLien() public {
        if (!_fork()) return;
        (EWBTokenBoundAccount account, address holder) = _setup(LIEN + 5 ether);
        vm.prank(holder);
        account.setLien(CONTROLLER, uint128(LIEN));

        vm.prank(holder);
        (bool ok, bytes4 selector) = _callAccount(
            account, abi.encodeWithSelector(EWBTokenBoundAccount.releaseLien.selector)
        );
        require(
            !ok && selector == EWBTokenBoundAccount.NotLienController.selector,
            "holder released the lender lien"
        );
        vm.prank(holder);
        (ok, selector) = _callAccount(
            account,
            abi.encodeWithSelector(
                EWBTokenBoundAccount.claimLien.selector, LENDER, uint256(0), bytes("")
            )
        );
        require(
            !ok && selector == EWBTokenBoundAccount.NotLienController.selector,
            "holder claimed the lender lien"
        );
        require(
            account.lienWETH() == LIEN && account.lienController() == CONTROLLER,
            "lien changed on an unauthorized call"
        );
    }

    function testForkRecoveryCannotGrantWethAllowance() public {
        require(_fork(), "authenticated fork RPC required");
        (EWBTokenBoundAccount account, address holder) = _setup(LIEN + 5 ether);
        vm.prank(holder);
        account.setLien(CONTROLLER, uint128(LIEN));
        vm.prank(CONTROLLER);
        (bool ok, bytes4 selector) = _callAccount(account,
            abi.encodeWithSelector(EWBTokenBoundAccount.claimLien.selector, WETH, uint256(0),
                abi.encodeWithSelector(IWETH9Lien.approve.selector, SPENDER, type(uint256).max)));
        require(!ok && selector == EWBTokenBoundAccount.WethAllowanceLocked.selector, "recovery approval allowed");
        require(account.lienWETH() == LIEN && account.lienController() == CONTROLLER, "lien changed");
        require(IWETH9Lien(WETH).allowance(address(account), SPENDER) == 0, "allowance changed");
        require(IWETH9Lien(WETH).balanceOf(address(account)) == LIEN + 5 ether, "balance changed");
    }
}
