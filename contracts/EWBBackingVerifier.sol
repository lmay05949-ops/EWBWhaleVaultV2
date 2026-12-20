// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/// @title EWBBackingVerifier
/// @notice Read-only verification of the ERC-6551 accounts and WETH backing for
///         the three fresh EWB rights (22 / 315 / 315 WETH). It reads each
///         account's code, its `token()` binding and its WETH balance
///         independently, and it never reports a predicted address as backed:
///
/// @dev Read this before using a value:
///      - The recorded implementation 0xCe3f74Ca16E044098d5ABE93d4c2966a7Eb6f0FC
///        had 0 code bytes at block 26672361 (F-8). While the implementation
///        or the account has no code, `status` is "Not deployed" and
///        `confirmed` is false, even if WETH sits at the predicted address.
///      - WETH is the canonical 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2. It is
///        1:1 redeemable for ETH by `withdraw`, not USDC, and the ETH it pays
///        out goes to the account that calls withdraw, not to a holder's EOA.
///      - Each right's balance is read from its own account through the
///        canonical registry 0x000000006551c19487814612e58FE06813775758. The
///        three accounts must be distinct; the same WETH balance is never
///        counted twice.
///      - The 652 ETH target is reported only when all three rights are
///        confirmed. A missing account is not a zero balance and is not
///        deposited backing.
///      - Not deployed and not audited. This is a read helper, not a vault.
interface IERC6551RegistryVerifier {
    function account(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external view returns (address account);
}

interface IERC20BalanceVerifier {
    function balanceOf(address account) external view returns (uint256);
}

interface IERC6551AccountVerifier {
    function token() external view returns (uint256 chainId, address tokenContract, uint256 tokenId);
}

contract EWBBackingVerifier {
    address public constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address public constant COLLECTION = 0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4;
    address public constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    uint256 public constant CHAIN_ID = 1;
    bytes32 public constant SALT = bytes32(0);

    uint256 public constant EXPECTED_RIGHT_1_WETH = 22 ether;
    uint256 public constant EXPECTED_RIGHT_2_WETH = 315 ether;
    uint256 public constant EXPECTED_RIGHT_3_WETH = 315 ether;
    uint256 public constant EXPECTED_TOTAL_WETH = 652 ether;

    struct RightRead {
        uint256 tokenId;
        address account;
        bool implementationDeployed;
        bool accountDeployed;
        bool bound;
        uint256 wethBalance;
        uint256 expectedWeth;
        bool confirmed;
        string status;
    }

    address public immutable implementation;

    error DuplicateTokenId(uint256 tokenId);
    error SharedAccount(address account);

    constructor(address implementation_) {
        implementation = implementation_;
    }

    /// @notice Read one right: its account, code, binding and WETH balance.
    ///         `status` is "Backed" only when the implementation and the
    ///         account have code, `token()` is bound to this collection and
    ///         token ID on chain 1, and the balance equals `expectedWeth`.
    function readRight(uint256 tokenId, uint256 expectedWeth)
        public
        view
        returns (RightRead memory r)
    {
        r.tokenId = tokenId;
        r.expectedWeth = expectedWeth;
        r.account = IERC6551RegistryVerifier(REGISTRY).account(
            implementation, SALT, CHAIN_ID, COLLECTION, tokenId
        );
        r.implementationDeployed = implementation.code.length > 0;
        r.accountDeployed = r.account != address(0) && r.account.code.length > 0;
        if (!r.implementationDeployed || !r.accountDeployed) {
            r.status = "Not deployed";
            return r;
        }

        r.bound = _bound(r.account, tokenId);
        r.wethBalance = IERC20BalanceVerifier(WETH).balanceOf(r.account);
        if (!r.bound) {
            r.status = "Not bound";
            return r;
        }
        if (r.wethBalance == 0) {
            r.status = "No backing";
            return r;
        }
        if (r.wethBalance != expectedWeth) {
            r.status = "Mismatch";
            return r;
        }
        r.confirmed = true;
        r.status = "Backed";
    }

    /// @notice Read the three agreed rights: 22 / 315 / 315 WETH. Their token
    ///         IDs must be distinct and so must their accounts. The confirmed
    ///         total sums only confirmed accounts, and `allConfirmed` is true
    ///         only when all three are backed for the exact expected amount.
    function readThree(uint256[3] calldata tokenIds)
        external
        view
        returns (
            RightRead[3] memory reads,
            bool allConfirmed,
            uint256 confirmedTotalWeth,
            uint256 targetTotalWeth
        )
    {
        if (
            tokenIds[0] == tokenIds[1] || tokenIds[0] == tokenIds[2]
                || tokenIds[1] == tokenIds[2]
        ) revert DuplicateTokenId(tokenIds[0]);

        uint256[3] memory expected =
            [EXPECTED_RIGHT_1_WETH, EXPECTED_RIGHT_2_WETH, EXPECTED_RIGHT_3_WETH];
        allConfirmed = true;
        for (uint256 i = 0; i < 3; i++) {
            reads[i] = readRight(tokenIds[i], expected[i]);
            targetTotalWeth += expected[i];
            for (uint256 j = 0; j < i; j++) {
                if (reads[i].account != address(0) && reads[i].account == reads[j].account) {
                    revert SharedAccount(reads[i].account);
                }
            }
            if (reads[i].confirmed) {
                confirmedTotalWeth += reads[i].wethBalance;
            } else {
                allConfirmed = false;
            }
        }
    }

    function _bound(address account, uint256 tokenId) private view returns (bool) {
        (bool ok, bytes memory data) =
            account.staticcall(abi.encodeWithSelector(IERC6551AccountVerifier.token.selector));
        if (!ok || data.length < 96) return false;
        (uint256 cid, address tc, uint256 tid) = abi.decode(data, (uint256, address, uint256));
        return cid == CHAIN_ID && tc == COLLECTION && tid == tokenId;
    }
}
