// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;
import "./EWBWholeSystemRevolvingFacility.sol";
/// Prototype: direct Circle USDC settlement, not Circle Mint or Aave integration.
contract EWBOTCLendingFacility {
    address public constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address public constant BENEFICIARY = 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf;
    uint256 public constant MAX_LIMIT = 1_000_000e6;
    address public immutable underwriter;
    address public immutable funder;
    bytes32 public immutable pledgeHash;
    uint256 public immutable expiresAt;
    bytes32 public immutable DOMAIN_SEPARATOR;
    uint256 public approvedLimit;
    uint256 public settlementLimit;
    uint256 public outstanding;
    bool public securityAccepted;
    bool public suspended;
    uint256 private entered=1;
    mapping(uint8=>uint256) public nonce;
    event Decision(uint8 indexed stage,uint256 nonce,uint256 amount);
    event Drawn(uint256 amount);
    event Repaid(uint256 amount);
    constructor(address u,address f,bytes32 p,uint256 expiry) {
        require(block.chainid==1 && u!=address(0) && f!=address(0) && u!=BENEFICIARY && f!=BENEFICIARY && p!=bytes32(0) && expiry>block.timestamp,"config");
        underwriter=u; funder=f; pledgeHash=p; expiresAt=expiry;
        DOMAIN_SEPARATOR=keccak256(abi.encode(keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),keccak256("EWB OTC"),keccak256("1"),block.chainid,address(this)));
    }
    modifier guard(){require(entered==1,"reentrancy");entered=2;_;entered=1;}
    function decisionDigest(uint8 stage,uint256 amount) public view returns(bytes32){
        return keccak256(abi.encodePacked(hex"1901",DOMAIN_SEPARATOR,keccak256(abi.encode(keccak256("Decision(uint8 stage,bytes32 pledgeHash,uint256 amount,uint256 nonce,uint256 expiresAt)"),stage,pledgeHash,amount,nonce[stage],expiresAt))));
    }
    function verify(uint8 stage,uint256 amount,bytes calldata sig,address signer) private {
        require(!suspended && block.timestamp<expiresAt && sig.length==65,"inactive/signature");
        bytes32 r; bytes32 s; uint8 v;
        assembly { r := calldataload(sig.offset) s := calldataload(add(sig.offset,32)) v := byte(0,calldataload(add(sig.offset,64))) }
        require((v==27||v==28)&&uint256(s)<=0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0 && ecrecover(decisionDigest(stage,amount),v,r,s)==signer,"signature");
        emit Decision(stage,nonce[stage]++,amount);
    }
    function acceptSecurity(bytes32 p,bytes calldata sig) external {require(p==pledgeHash&&!securityAccepted,"pledge");verify(1,0,sig,underwriter);securityAccepted=true;}
    function approveCredit(uint256 limit,bytes calldata sig) external {require(securityAccepted&&limit>0&&limit<=MAX_LIMIT&&limit>=outstanding,"credit");verify(2,limit,sig,funder);approvedLimit=limit;settlementLimit=0;}
    function authorizeSettlement(uint256 amount,bytes calldata sig) external {require(approvedLimit>0&&amount>0&&amount<=approvedLimit,"settlement");verify(3,amount,sig,funder);settlementLimit=amount;}
    function suspend() external {require(msg.sender==funder||msg.sender==underwriter||msg.sender==BENEFICIARY,"authority");suspended=true;}
    function handshakeStatus() external view returns(bool,bool,bool){bool live=!suspended&&block.timestamp<expiresAt;return(live&&securityAccepted,live&&approvedLimit>0,availableCredit()>0);}
    function creditState() external view returns(bool,bytes32,uint256,uint256,uint256){return(!suspended&&securityAccepted&&settlementLimit>0,pledgeHash,expiresAt,approvedLimit,outstanding);}
    function availableCredit() public view returns(uint256 n){
        if(suspended||!securityAccepted||block.timestamp>=expiresAt||outstanding>=approvedLimit||outstanding>=settlementLimit)return 0;
        n=approvedLimit-outstanding;uint256 a=settlementLimit-outstanding;if(a<n)n=a;
        a=IRevolvingUSDC(USDC).balanceOf(funder);if(a<n)n=a;
        a=IRevolvingUSDC(USDC).allowance(funder,address(this));if(a<n)n=a;
    }
    function drawdown(uint256 amount) external guard {require(msg.sender==BENEFICIARY&&amount>0&&amount<=availableCredit(),"draw denied");outstanding+=amount;require(IRevolvingUSDC(USDC).transferFrom(funder,BENEFICIARY,amount),"transfer");emit Drawn(amount);}
    function repay(uint256 amount) external guard {require(amount>0&&amount<=outstanding,"repay");outstanding-=amount;require(IRevolvingUSDC(USDC).transferFrom(msg.sender,funder,amount),"transfer");emit Repaid(amount);}
}
