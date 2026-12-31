// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import {EWBUnmintedRightsVault as Vault} from "../contracts/EWBUnmintedRightsVault.sol";
import {EWBUnmintedDeedAccount as TBA} from "../contracts/EWBUnmintedDeedAccount.sol";
import {EWBMintingRightsAuthority as Authority} from "../contracts/EWBMintingRightsAuthority.sol";

interface VmDeedStress {
    function envOr(string calldata name, string calldata defaultValue) external returns (string memory);
    function envOr(string calldata name, uint256 defaultValue) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias) external returns (uint256);
    function createSelectFork(string calldata urlOrAlias, uint256 blockNumber) external returns (uint256);
    function prank(address sender) external;
    function warp(uint256 timestamp) external;
    function expectRevert(bytes calldata revertData) external;
}

interface IStressRegistry {
    function createAccount(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external returns (address);
}

/// @notice Real recorder contract used against live Mainnet fork state. It
///         exposes the facility recorder surface the authority expects and can
///         report a USDC obligation or fail its read.
contract DeedForkRecorder {
    address public provider;
    address public authority;
    bool public revertRead;
    mapping(uint256 => uint256) private _outstanding;

    constructor(address authority_, address provider_) {
        authority = authority_;
        provider = provider_;
    }

    function setOutstanding(uint256 lockId, uint256 amount) external {
        _outstanding[lockId] = amount;
    }

    function setRevertRead(bool enabled) external {
        revertRead = enabled;
    }

    function outstandingByLock(uint256 lockId) external view returns (uint256) {
        if (revertRead) revert("recorder unavailable");
        return _outstanding[lockId];
    }
}

/// @notice Live Mainnet fork stress tests for the deed-only sequence, using the
///         real ERC-6551 registry, collection (#761/#871 unminted), and vault
///         oracle. No mocked calls: only fork selection, pranks and time warps.
///         Runs when FORK_RPC_URL/MAINNET_RPC_URL is configured.
contract DeedStressTest {
    VmDeedStress private constant vm = VmDeedStress(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    address private constant OWNER = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    address private constant NFT = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address private constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address private constant ORACLE = 0x5a82a37899219f58cBd21D7F1873554eb5A21bEe;
    address private constant ZERO_DEBT_PROVIDER = 0x000000000000000000000000000000000000dEaD;
    bytes32 private constant DEED = 0x0f33fe0857a45ce51343d69f5d8e7f91cf598bf3218722ff56fd2f2937eb24af;
    string private constant PURPOSE =
        "EWB minting-rights deed: unminted rights 761 and 871, 315 ETH each, 630 ETH combined, 730 days";

    function _fork() private returns (bool) {
        string memory rpc = vm.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) rpc = vm.envOr("MAINNET_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return false;
        uint256 forkBlock = vm.envOr("FORK_BLOCK_NUMBER", uint256(0));
        if (forkBlock > 0) vm.createSelectFork(rpc, forkBlock);
        else vm.createSelectFork(rpc);
        return true;
    }

    function ids() private pure returns (uint256[] memory out) {
        out = new uint256[](2);
        out[0] = 761;
        out[1] = 871;
    }

    /// @dev Deploys the stack and runs the production sequence; binds only when requested.
    function _prepare(uint256 margin, bool withRecorder, bool bind)
        private
        returns (Vault, Authority, DeedForkRecorder, address)
    {
        address impl = address(new TBA());
        Vault vault = new Vault(ORACLE);
        Authority authority = new Authority(impl, address(vault));
        address account761;
        address account871;
        vm.prank(OWNER);
        account761 = IStressRegistry(REGISTRY).createAccount(impl, bytes32(0), 1, NFT, 761);
        vm.prank(OWNER);
        account871 = IStressRegistry(REGISTRY).createAccount(impl, bytes32(0), 1, NFT, 871);
        vm.prank(OWNER);
        authority.setImplementationApproval(impl, true);
        vm.prank(OWNER);
        authority.setAuthority(761);
        vm.prank(OWNER);
        authority.setAuthority(871);
        vm.prank(OWNER);
        TBA(payable(account761)).configureDeedRole(address(authority), OWNER);
        vm.prank(OWNER);
        TBA(payable(account871)).configureDeedRole(address(authority), OWNER);
        vm.prank(OWNER);
        vault.setDeedAuthority(address(authority));
        vm.prank(OWNER);
        vault.lockDeedRights(ids(), PURPOSE, block.timestamp + 730 days + margin);
        vm.prank(OWNER);
        authority.approveDeedByController(DEED, 761);
        vm.prank(OWNER);
        authority.approveDeedByController(DEED, 871);
        DeedForkRecorder recorder;
        if (withRecorder) {
            recorder = new DeedForkRecorder(address(authority), ZERO_DEBT_PROVIDER);
            vm.prank(OWNER);
            authority.setRecorder(address(recorder));
        }
        if (bind) {
            vm.prank(OWNER);
            authority.bindLock(1, DEED);
        }
        return (vault, authority, recorder, account761);
    }

    function testForkFullSequenceMaturityBoundaryReleaseAndUnlock() public {
        if (!_fork()) return;
        (Vault vault, Authority authority,,) = _prepare(0, false, true);
        uint256 expiry = authority.expiresAt();
        require(authority.enforced(block.timestamp), "not enforced");
        require(authority.deedValueEth() == 630 ether, "declared face");
        require(authority.oracleFloorEth() > 0 && authority.oracleFloorEth() != 315 ether, "live floor separate");
        require(authority.recorder() == address(0), "deed-only no recorder");

        vm.warp(expiry - 1);
        vm.prank(OWNER);
        vm.expectRevert(abi.encodeWithSelector(Authority.NotMatured.selector, expiry));
        authority.release();
        vm.warp(expiry);
        vm.prank(OWNER);
        authority.release();
        require(!authority.locked() && !authority.enforced(block.timestamp), "released at expiry");
        vm.warp(expiry + 1 days);
        vm.prank(OWNER);
        vault.unlockDeedRights(1);
        require(!vault.isMintingRightLocked(761) && !vault.isMintingRightLocked(871), "unlocked");
    }

    function testForkMaturityEarlyUnlockAndDuplicatePledge() public {
        if (!_fork()) return;
        (Vault vault, Authority authority,,) = _prepare(0, false, true);
        uint256 expiry = authority.expiresAt();
        vm.prank(OWNER);
        vm.expectRevert(abi.encodeWithSelector(Vault.RightAlreadyLocked.selector, 761));
        vault.lockDeedRights(ids(), "second pledge", block.timestamp + 730 days);
        vm.prank(OWNER);
        vm.expectRevert(abi.encodeWithSelector(Vault.LockNotExpired.selector, 1, expiry));
        vault.unlockDeedRights(1);
        vm.prank(OWNER);
        vm.expectRevert(abi.encodeWithSelector(Authority.InvalidState.selector));
        authority.bindLock(2, keccak256("second bind"));
    }

    function testForkDelayedInclusionRevertsWithoutMargin() public {
        if (!_fork()) return;
        (, Authority authority,,) = _prepare(0, false, false);
        vm.warp(block.timestamp + 1);
        vm.prank(OWNER);
        vm.expectRevert(abi.encodeWithSelector(Authority.TermTooShort.selector));
        authority.bindLock(1, DEED);
        require(!authority.locked(), "bind failed closed");
    }

    function testForkDelayedInclusionKeepsMinimumWithMargin() public {
        if (!_fork()) return;
        (, Authority authority,,) = _prepare(2 days, false, false);
        uint256 expiry = block.timestamp + 730 days + 2 days;
        vm.warp(block.timestamp + 1 days);
        vm.prank(OWNER);
        authority.bindLock(1, DEED);
        require(authority.locked(), "bound after delay");
        require(authority.expiresAt() == expiry, "expiry preserved");
        require(authority.expiresAt() >= block.timestamp + 730 days, "730-day minimum kept");
    }

    function testForkRecorderZeroDebtAndFailClosedRelease() public {
        if (!_fork()) return;
        (Vault vault, Authority authority, DeedForkRecorder recorder,) = _prepare(0, true, true);
        uint256 expiry = authority.expiresAt();
        vm.warp(expiry);
        recorder.setOutstanding(1, 5_000e6);
        vm.prank(OWNER);
        vm.expectRevert(abi.encodeWithSelector(Authority.UsdcOutstanding.selector, 5_000e6));
        authority.release();
        recorder.setOutstanding(1, 0);
        recorder.setRevertRead(true);
        vm.prank(OWNER);
        vm.expectRevert(abi.encodeWithSelector(Authority.UsdcDebtUnreadable.selector, 1));
        authority.release();
        recorder.setRevertRead(false);
        vm.prank(OWNER);
        authority.release();
        require(!authority.locked(), "released with readable zero");
        vm.prank(OWNER);
        vault.unlockDeedRights(1);
        require(!vault.isMintingRightLocked(761), "unlocked");
    }

    function testForkOracleFloorAndDeclaredFaceRemainSeparate() public {
        if (!_fork()) return;
        (Vault vault, Authority authority,,) = _prepare(0, false, true);
        Authority.DeedView memory d = authority.deedStatus(761);
        require(d.faceValuePerRight == 315 ether && d.combinedDeedValue == 630 ether, "declared face");
        require(d.oracleFloor == authority.oracleFloorEth() && d.oracleFloor > 0, "live oracle floor");
        require(d.oracleFloor != d.faceValuePerRight, "floor is not the face");
        (uint256 faceEth, uint256 faceUsd) = vault.calculateFaceValue(ids());
        require(faceEth == 630 ether && faceUsd > 0, "vault face");
    }
}
