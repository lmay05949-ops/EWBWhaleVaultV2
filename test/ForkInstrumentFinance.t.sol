// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../contracts/EWBFloorOracleFresh.sol";
import "../contracts/EWBWhaleVaultLifecycle.sol";
import "../contracts/EWBCreditBridge.sol";
import "../contracts/EWBTokenBoundAccount.sol";
import "../contracts/AtomicErc6551Token.sol";

interface VmInstrumentFinance {
    function envOr(string calldata name, string calldata defaultValue)
        external
        returns (string memory);
    function envOr(string calldata name, uint256 defaultValue) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias, uint256 blockNumber)
        external
        returns (uint256);
    function prank(address sender) external;
    function deal(address who, uint256 balance) external;
}

interface IERC721InstrumentFinance {
    function ownerOf(uint256 tokenId) external view returns (address);
}

interface IERC20InstrumentFinance {
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
}

interface IERC6551RegistryInstrumentFinance {
    function createAccount(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external returns (address);
}

/// @notice Mainnet-fork instrument and finance figures for the EWB rights.
///         On a Mainnet fork the real collection, the real Chainlink ETH/USD
///         feed, the real USDC and the canonical ERC-6551 registry are read,
///         and the approved rights are turned into:
///           - instrument values: the face of each right in ETH and USD at
///             the fork's own ETH/USD price, and the USDC-backed Atomic
///             token whose supply is the owner wallet's live USDC read;
///           - finance values: the USDC credit the credit bridge allows for
///             each right at 81% LTV, the per-lock 200,000 USDC cap that
///             binds on top of it, what a 1,000,000 USDC facility needs in
///             ETH/USD to be covered, and (state-driven) a real 1 USDC loan
///             drawn from the owner wallet's own USDC against right 4283.
///         Each value is emitted as an event for the run record and is
///         asserted against the contract formula. The fork's approved 22 /
///         315 / 315 ETH face is placed in the right's own ERC-6551 account
///         on the fork only (the canonical account has no code on Mainnet
///         today). Nothing is broadcast: the fork only simulates, and the
///         tests return when FORK_RPC_URL is empty or the fork is not
///         Mainnet.
contract ForkInstrumentFinanceTest {
    struct FinanceTierResult {
        uint256 faceETH;
        uint256 faceUSD;
        uint256 credit;
        uint256 drawable;
    }

    struct FinancedClaimState {
        uint256 faceETH;
        uint256 expiresAt;
        uint256 principalUsdc;
        uint256 claimUsdc;
        uint256 loanId;
        uint256 dueAt;
    }

    VmInstrumentFinance private constant vm =
        VmInstrumentFinance(address(uint160(uint256(keccak256("hevm cheat code")))));

    address private constant COLLECTION = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address private constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address private constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address private constant ETH_USD_FEED = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419;

    uint8 private constant TIER_EPIC = 0;
    uint8 private constant TIER_SUPER_RARE = 1;
    uint256 private constant EPIC_FACE = 315 ether;
    uint256 private constant SUPER_RARE_FACE = 22 ether;
    uint256 private constant TOTAL_FACE = 652 ether;

    uint256 private constant LTV_BPS = 8100;
    uint256 private constant MAX_DEVIATION_BPS = 500;
    uint256 private constant PER_LOCK_CAP_USDC = 200_000e6;
    uint256 private constant FACILITY_USDC = 1_000_000e6;
    uint256 private constant USDC_UNIT = 1e12;
    uint256 private constant ONE_USDC = 1e6;

    event InstrumentRight(
        uint256 indexed tokenId, uint8 tier, uint256 faceETH, uint256 faceUSD, uint256 ethUsd
    );
    event InstrumentTotal(uint256 faceETH, uint256 faceUSD, uint256 ethUsd);
    event UsdcInstrument(uint256 usdcBacking, uint256 atomicSupply, address backingAddress);
    event FinanceLock(
        uint256 indexed lockId,
        uint256 tier,
        uint256 faceETH,
        uint256 faceUSD,
        uint256 ltvCreditUsdc,
        uint256 perLockCapUsdc,
        uint256 drawableUsdc
    );
    event FinanceTotal(
        uint256 faceETH,
        uint256 faceUSD,
        uint256 ltvCreditUsdc,
        uint256 capBoundUsdc,
        uint256 facilityUsdc,
        uint256 facilityShortfallUsdc,
        uint256 requiredEthUsdForFacility
    );
    event FinanceDraw(
        uint256 indexed lockId,
        uint256 principalUsdc,
        uint256 outstandingUsdc,
        uint256 dueAt,
        uint256 expiresAt,
        uint256 requiredFaceETH
    );

    function _fork() private returns (bool) {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return false;
        uint256 forkBlock = vm.envOr("FORK_BLOCK_NUMBER", uint256(0));
        if (forkBlock > 0) vm.createSelectFork(rpc, forkBlock);
        else vm.createSelectFork(rpc);
        return true;
    }

    function _freshOracle() private returns (EWBFloorOracleFresh oracle) {
        oracle = new EWBFloorOracleFresh(ETH_USD_FEED);
        vm.prank(OWNER);
        oracle.setTierFloor(TIER_EPIC, EPIC_FACE);
        vm.prank(OWNER);
        oracle.setTierFloor(TIER_SUPER_RARE, SUPER_RARE_FACE);
        // The fork block's latest feed round can sit past the one-hour
        // window; the fresh oracle's own window is widened for the read.
        vm.prank(OWNER);
        oracle.setChainlinkMaxAge(7 days);
    }

    /// 1. Instrument: each approved right's face in ETH and in USD at the
    /// fork's own Chainlink ETH/USD price (4283 = 22 ETH, 5919 and 6037 =
    /// 315 ETH each: 652 ETH total; the fresh deed rights 9332 / 9246 / 8949
    /// read the same 315 / 315 / 22 ETH face).
    function testForkRightsInstrumentOnMainnet() public {
        if (!_fork()) return;
        if (block.chainid != 1) return;

        uint256[] memory tokenIds = new uint256[](6);
        uint8[] memory tiers = new uint8[](6);
        tokenIds[0] = 4283;
        tiers[0] = TIER_SUPER_RARE;
        tokenIds[1] = 5919;
        tiers[1] = TIER_EPIC;
        tokenIds[2] = 6037;
        tiers[2] = TIER_EPIC;
        tokenIds[3] = 9332;
        tiers[3] = TIER_EPIC;
        tokenIds[4] = 9246;
        tiers[4] = TIER_EPIC;
        tokenIds[5] = 8949;
        tiers[5] = TIER_SUPER_RARE;

        for (uint256 i = 0; i < tokenIds.length; i++) {
            require(
                IERC721InstrumentFinance(COLLECTION).ownerOf(tokenIds[i]) == OWNER,
                "token is not held by the owner wallet at this fork block"
            );
        }

        EWBFloorOracleFresh oracle = _freshOracle();
        uint256 ethUsd = oracle.getETHUSDPrice();
        require(ethUsd > 0, "the fork has no ETH/USD price");

        EWBTokenBoundAccount implementation = new EWBTokenBoundAccount();
        EWBWhaleVaultLifecycle vault =
            new EWBWhaleVaultLifecycle(address(oracle), address(implementation));
        vm.prank(OWNER);
        vault.setTokenTiers(tokenIds, tiers);

        for (uint256 i = 0; i < tokenIds.length; i++) {
            uint256[] memory one = new uint256[](1);
            one[0] = tokenIds[i];
            (uint256 faceETH, uint256 faceUSD) = vault.calculateFaceValue(one);
            uint256 expectedFace = tiers[i] == TIER_EPIC ? EPIC_FACE : SUPER_RARE_FACE;
            require(faceETH == expectedFace, "face is not the tier's approved face");
            require(faceUSD == (faceETH * ethUsd) / 1e18, "USD face is not face * ETH/USD");
            emit InstrumentRight(tokenIds[i], tiers[i], faceETH, faceUSD, ethUsd);
        }

        uint256[] memory agreed = new uint256[](3);
        agreed[0] = 4283;
        agreed[1] = 5919;
        agreed[2] = 6037;
        (uint256 faceAgreed, uint256 usdAgreed) = vault.calculateFaceValue(agreed);
        require(faceAgreed == TOTAL_FACE, "the agreed three rights are not 652 ETH");
        require(
            usdAgreed == (faceAgreed * ethUsd) / 1e18,
            "the agreed USD face is not face * ETH/USD"
        );
        emit InstrumentTotal(faceAgreed, usdAgreed, ethUsd);
    }

    /// 2. Instrument: the Atomic ERC-6551 token is 1:1 backed by the owner
    /// wallet's real USDC read at this fork block (supply = USDC balance *
    /// 1e12); no USDC is moved.
    function testForkUsdcInstrumentOnMainnet() public {
        if (!_fork()) return;
        if (block.chainid != 1) return;

        uint256 ownerUsdc = IERC20InstrumentFinance(USDC).balanceOf(OWNER);
        if (ownerUsdc == 0) return; // state-driven: no USDC at this fork block

        vm.prank(OWNER);
        AtomicErc6551Token token = new AtomicErc6551Token("EWB Atomic 6551", "EWBA6551", OWNER);
        require(token.backingAddress() == OWNER, "backing is not the owner wallet");
        require(token.backingUsdc() == ownerUsdc, "backing read is not the live USDC read");
        require(token.totalSupply() == ownerUsdc * USDC_UNIT, "supply is not USDC * 1e12");
        require(token.balanceOf(OWNER) == token.totalSupply(), "supply is not at the owner");
        require(token.fullyBacked(), "the Atomic token does not read fully backed");
        emit UsdcInstrument(ownerUsdc, token.totalSupply(), OWNER);
    }

    /// 3. Finance: for the three approved rights (22 / 315 / 315 ETH), the
    /// USDC credit the bridge allows at 81% LTV and the fork's ETH/USD price,
    /// the per-lock 200,000 USDC cap that binds on top of it, the total
    /// drawable under the cap, the shortfall to a 1,000,000 USDC facility,
    /// and the ETH/USD price at which 81% LTV on 652 ETH covers it.
    function testForkFinanceCapacityOnMainnet() public {
        if (!_fork()) return;
        if (block.chainid != 1) return;

        uint256 ethUsd;
        EWBWhaleVaultLifecycle vault;
        EWBCreditBridge bridge;
        {
            EWBFloorOracleFresh oracle = _freshOracle();
            ethUsd = oracle.getETHUSDPrice();
            require(ethUsd > 0, "the fork has no ETH/USD price");

            vault = new EWBWhaleVaultLifecycle(
                address(oracle), address(new EWBTokenBoundAccount())
            );
            bridge = new EWBCreditBridge();
            bridge.setVault(address(vault));
            bridge.setOracle(address(oracle));
            bridge.setUsdc(USDC);
            bridge.setFundingAddress(OWNER);
            bridge.setMaxPerLockUsdc(PER_LOCK_CAP_USDC);
            bridge.setLtvBps(LTV_BPS);
            bridge.setMaxDeviationBps(MAX_DEVIATION_BPS);
            bridge.setTermSeconds(vault.LOCK_TERM());
            vm.prank(OWNER);
            vault.setCreditBridge(address(bridge));
        }

        uint256[3] memory ids = [uint256(4283), 5919, 6037];
        uint8[3] memory tiers = [TIER_SUPER_RARE, TIER_EPIC, TIER_EPIC];
        uint256 totalFaceETH;
        uint256 totalFaceUSD;
        uint256 totalCredit;
        uint256 totalDrawable;
        for (uint256 i = 0; i < tiers.length; i++) {
            FinanceTierResult memory r =
                _financeTier(vault, bridge, ids[i], tiers[i], ethUsd);
            totalFaceETH += r.faceETH;
            totalFaceUSD += r.faceUSD;
            totalCredit += r.credit;
            totalDrawable += r.drawable;
        }
        require(totalFaceETH == TOTAL_FACE, "the three rights are not 652 ETH");
        require(
            totalFaceUSD == (TOTAL_FACE * ethUsd) / 1e18, "total USD face is not 652 ETH * price"
        );

        uint256 facilityShortfall =
            FACILITY_USDC > totalDrawable ? FACILITY_USDC - totalDrawable : 0;
        uint256 requiredEthUsd = _requiredEthUsdForFacility(TOTAL_FACE);
        emit FinanceTotal(
            totalFaceETH,
            totalFaceUSD,
            totalCredit,
            totalDrawable,
            FACILITY_USDC,
            facilityShortfall,
            requiredEthUsd
        );
    }

    function _financeTier(
        EWBWhaleVaultLifecycle vault,
        EWBCreditBridge bridge,
        uint256 tokenId,
        uint8 tier,
        uint256 ethUsd
    ) private returns (FinanceTierResult memory r) {
            vm.prank(OWNER);
            uint256 lockId = vault.reserveRight(tier, "right instrument to finance", 0);
            (, r.faceETH, r.faceUSD,,,,) = vault.getLock(lockId);
            uint256 expectedFace = tier == TIER_EPIC ? EPIC_FACE : SUPER_RARE_FACE;
            require(r.faceETH == expectedFace, "lock face is not the approved tier face");
            require(r.faceUSD == (r.faceETH * ethUsd) / 1e18, "lock USD face is not face * ETH/USD");
            uint256[] memory tierIds = new uint256[](1);
            uint8[] memory tierValues = new uint8[](1);
            tierIds[0] = tokenId;
            tierValues[0] = tier;
            vm.prank(OWNER);
            vault.setTokenTiers(tierIds, tierValues);
            address account = IERC6551RegistryInstrumentFinance(REGISTRY).createAccount(
                vault.accountImplementation(), bytes32(0), 1, COLLECTION, tokenId
            );
            vm.deal(account, r.faceETH);
            vm.prank(OWNER);
            EWBTokenBoundAccount(payable(account)).setLien(
                address(vault), uint128(r.faceETH)
            );
            vm.prank(OWNER);
            vault.bindRight(lockId, tokenId);
            r.credit = bridge.maxCreditForLock(lockId);
            require(
                r.credit == _maxCreditUsdc(r.faceETH, ethUsd),
                "maxCreditForLock is not the face, LTV and ETH/USD formula"
            );
            r.drawable = r.credit < PER_LOCK_CAP_USDC ? r.credit : PER_LOCK_CAP_USDC;
            emit FinanceLock(
                lockId, tier, r.faceETH, r.faceUSD, r.credit, PER_LOCK_CAP_USDC, r.drawable
            );
    }

    /// 4. Finance: draw a real 1 USDC loan from the owner wallet's own USDC
    /// against right 4283 (22 ETH face) in one bind-and-finance call, at the
    /// fork's ETH/USD price and 81% LTV, and check the loan's recorded
    /// terms, the deployed credit in ETH and the required face. State-driven:
    /// runs only when the owner wallet holds 4283 and at least 1 USDC at the
    /// fork block.
    function testForkFinance4283WithRealUsdcOnMainnet() public {
        if (!_fork()) return;
        if (block.chainid != 1) return;
        if (IERC721InstrumentFinance(COLLECTION).ownerOf(4283) != OWNER) return;
        uint256 ownerUsdc = IERC20InstrumentFinance(USDC).balanceOf(OWNER);
        if (ownerUsdc < ONE_USDC) return;

        EWBFloorOracleFresh oracle = _freshOracle();
        uint256 ethUsd = oracle.getETHUSDPrice();
        require(ethUsd > 0, "the fork has no ETH/USD price");

        EWBTokenBoundAccount implementation = new EWBTokenBoundAccount();
        EWBWhaleVaultLifecycle vault =
            new EWBWhaleVaultLifecycle(address(oracle), address(implementation));
        EWBCreditBridge bridge = new EWBCreditBridge();
        bridge.setVault(address(vault));
        bridge.setOracle(address(oracle));
        bridge.setUsdc(USDC);
        bridge.setFundingAddress(OWNER);
        bridge.setMaxPerLockUsdc(PER_LOCK_CAP_USDC);
        bridge.setLtvBps(LTV_BPS);
        bridge.setMaxDeviationBps(MAX_DEVIATION_BPS);
        bridge.setTermSeconds(vault.LOCK_TERM());
        vm.prank(OWNER);
        vault.setCreditBridge(address(bridge));

        uint256[] memory ids = new uint256[](1);
        uint8[] memory tiers = new uint8[](1);
        ids[0] = 4283;
        tiers[0] = TIER_SUPER_RARE;
        vm.prank(OWNER);
        vault.setTokenTiers(ids, tiers);
        vm.prank(OWNER);
        uint256 lockId = vault.reserveRight(TIER_SUPER_RARE, "EWB right 4283 instrument finance", 0);

        address account = IERC6551RegistryInstrumentFinance(REGISTRY).createAccount(
            address(implementation), bytes32(0), 1, COLLECTION, 4283
        );
        require(account.code.length != 0, "account has no code on the fork");
        // The canonical account has no code on Mainnet today; on the fork
        // the approved 22 ETH backing is placed in the right's own account.
        vm.deal(account, SUPER_RARE_FACE);
        vm.prank(OWNER);
        EWBTokenBoundAccount(payable(account)).setLien(address(vault), uint128(SUPER_RARE_FACE));

        vm.prank(OWNER);
        IERC20InstrumentFinance(USDC).approve(address(bridge), ONE_USDC);
        vm.prank(OWNER);
        vault.bindAndFinance(lockId, 4283, address(0xBEEF), ONE_USDC);

        require(
            vault.stateOf(lockId) == EWBWhaleVaultLifecycle.State.Financed,
            "not financed on the fork"
        );
        require(bridge.outstandingDebt(lockId) == ONE_USDC, "outstanding is not 1 USDC");
        require(
            IERC20InstrumentFinance(USDC).balanceOf(address(0xBEEF)) == ONE_USDC,
            "borrower did not receive 1 USDC"
        );
        require(
            IERC20InstrumentFinance(USDC).balanceOf(OWNER) == ownerUsdc - ONE_USDC,
            "owner USDC did not fall by 1"
        );

        _assertFinancedClaim(vault, bridge, lockId, ethUsd);
    }

    function _assertFinancedClaim(EWBWhaleVaultLifecycle vault, EWBCreditBridge bridge, uint256 lockId, uint256 ethUsd) private {
        FinancedClaimState memory s = _readFinancedClaim(vault, lockId, ethUsd);
        require(s.principalUsdc == ONE_USDC && s.claimUsdc == ONE_USDC, "claim is not 1 USDC");
        require(s.loanId != 0, "no loan id");
        require(s.dueAt <= s.expiresAt, "the loan outlives the collateral");

        uint256 deployed = bridge.deployedForLock(lockId);
        uint256 requiredFace = bridge.requiredFaceETH(lockId);
        require(deployed == _deployedEthWei(ONE_USDC, ethUsd), "deployedForLock is not the formula");
        require(
            requiredFace == _requiredFaceETHFor(ONE_USDC, ethUsd),
            "requiredFaceETH is not the formula"
        );
        require(requiredFace <= s.faceETH, "required face is above the 22 ETH face");
        emit FinanceDraw(
            lockId, s.principalUsdc, bridge.outstandingDebt(lockId), s.dueAt, s.expiresAt, requiredFace
        );
    }

    function _readFinancedClaim(EWBWhaleVaultLifecycle vault, uint256 lockId, uint256 ethUsd)
        private
        view
        returns (FinancedClaimState memory s)
    {
        (, uint256 faceETH, uint256 faceUSD,, uint256 expiresAt, bool active,) = vault.getLock(lockId);
        require(active, "lock is not active");
        require(faceETH == SUPER_RARE_FACE, "face is not 22 ETH");
        require(faceUSD == (faceETH * ethUsd) / 1e18, "face USD is not face * ETH/USD");

        (uint256 principalUsdc,,,,,, uint256 claimUsdc, uint256 loanId, uint256 dueAt) = vault.claimOf(lockId);
        s = FinancedClaimState(faceETH, expiresAt, principalUsdc, claimUsdc, loanId, dueAt);
    }

    function _maxCreditUsdc(uint256 faceETH, uint256 ethUsd) private pure returns (uint256) {
        uint256 usd18 = (faceETH * ethUsd) / 1e18;
        return (usd18 * LTV_BPS * ONE_USDC) / (10000 * 1e18);
    }

    /// @dev The ETH wei equivalent of a USDC base-unit principal, rounded up,
    /// as the bridge's deployedForLock records a 6-decimal USDC loan.
    function _deployedEthWei(uint256 usdcBase, uint256 ethUsd) private pure returns (uint256) {
        uint256 numerator = usdcBase * 1e18 * 1e18;
        uint256 denominator = ONE_USDC * ethUsd;
        return (numerator + denominator - 1) / denominator;
    }

    function _requiredFaceETHFor(uint256 usdcBase, uint256 ethUsd)
        private
        pure
        returns (uint256)
    {
        uint256 deployed = _deployedEthWei(usdcBase, ethUsd);
        return (deployed * 10000 + LTV_BPS - 1) / LTV_BPS;
    }

    /// @dev The ETH/USD price (18 decimals) at which the 81% LTV credit on
    /// the full face covers a 1,000,000 USDC facility, rounded up.
    function _requiredEthUsdForFacility(uint256 faceETH) private pure returns (uint256) {
        uint256 usd18Needed = _ceilDiv(FACILITY_USDC * USDC_UNIT * 10000, LTV_BPS);
        return _ceilDiv(usd18Needed * 1e18, faceETH);
    }

    function _ceilDiv(uint256 a, uint256 b) private pure returns (uint256) {
        return (a + b - 1) / b;
    }
}
