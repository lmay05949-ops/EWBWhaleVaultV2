import test from 'node:test';
import assert from 'node:assert/strict';
import {sha256Canonical as hash} from '../scripts/canonical-digest.mjs';
import {verifyDecodedPreviewStrict as verify} from '../scripts/verify-decoded-preview.mjs';
const addr=x=>'0x'+x.repeat(40);
function baseline(){
 const registry='0x000000006551c19487814612E58FE06813775758',collection='0x0c06d6A17eb208A9BC7Bd698Eb6f22379209e3A4',impl=addr('3'),controller=addr('2'),blockHash='0x'+'ab'.repeat(32);
 const t={nonce:712,kind:'CREATE_ACCOUNT',to:registry,selector:'0x8a54c52f',decodedArgs:{implementation:impl,collection,chainId:1,salt:'0x'+'00'.repeat(32),tokenId:761},hasExecutableExport:false,hasSigningTrigger:false};
 const e={forkBlockHash:blockHash,lenderController:controller,controllerCodeVerified:true,implementationKeccakMatch:true,lockRevertVerified:true,drawdownSim:{targetUsdc:'10000000000',debtDeltaUsdc:'10000000000',minHealthFactor:'2000000000000000000',simulatedHealthFactor:'2400000000000000000',fundingVerified:true},candidateDigest:hash(t)};
 const p={publishStatus:'BLOCKED_DRY_RUN',chainId:1,forkBlockNumber:26727996,forkBlockHash:blockHash,lockDurationSeconds:63072000,nonceCheck:{expected:712,latest:712,pending:712},authority:{lenderController:controller,scopeApproved:true},attestations:{manifestSha256:hash(e),candidateDigest:hash(t)},candidates:[t],gateReceipts:['154','253-259','292-299','370-430','456-458','494-528','685-703','729-736'].map(id=>({id,status:'PASS'}))};
 const policy={scope:'SYNTHETIC_UNIT_ONLY',approvedForkBlock:26727996,approvedForkBlockHash:blockHash,registry,collection,boundAccount:addr('1'),pinnedLenderController:controller,approvedImplementations:[impl],tokenId:761,expectedRunnerDigest:hash(e)};
 return {p,e,policy,t};
}
function bind({p,e,policy,t}){e.candidateDigest=hash(t);p.attestations={candidateDigest:hash(t),manifestSha256:hash(e)};policy.expectedRunnerDigest=hash(e);}
test('positive baseline passes',()=>{const {p,e,policy}=baseline();assert.deepEqual(verify(p,policy,e),{status:'VERIFIED_SYNTHETIC_ONLY',scope:'SYNTHETIC_UNIT_ONLY',financialHold:true});
 const lien=baseline();lien.t.kind='CLAIM_LIEN';lien.t.to=lien.policy.boundAccount;bind(lien);assert.throws(()=>verify(lien.p,lien.policy,lien.e),{message:'FAIL_CLOSED: lien unsupported in synthetic verifier'});
 const wrongBlock=baseline();wrongBlock.p.forkBlockNumber=wrongBlock.policy.approvedForkBlock=26706000;assert.throws(()=>verify(wrongBlock.p,wrongBlock.policy,wrongBlock.e),{message:'FAIL_CLOSED: block'});
 const noncanonical=baseline();noncanonical.t.decodedArgs.tokenId=noncanonical.policy.tokenId='0x2f9';bind(noncanonical);assert.throws(()=>verify(noncanonical.p,noncanonical.policy,noncanonical.e),{message:'FAIL_CLOSED: registry'});
});
const cases=[
 ['fabricated_attestation_digests','manifest digest',b=>{b.p.attestations.manifestSha256='ff'.repeat(32)},false],
 ['null_controller_with_eight_pass','controller',b=>{b.p.authority.lenderController=null;b.e.lenderController=null}],
 ['unauthorized_claim_lien_destination','lien destination',b=>{b.t.kind='CLAIM_LIEN';b.t.to=b.policy.registry}],
 ['invalid_create_account_selector','registry',b=>{b.t.selector='0xdeadbeef'}],
 ['unknown_nested_property','schema',b=>{b.t.decodedArgs.overrideHook='bypass'}],
 ['hex_encoded_frozen_token_ids','frozen',b=>{b.t.decodedArgs.nested=[{pledgedTokens:['0x27c']}]}],
 ['negative_or_unsafe_nonce','nonce',b=>{b.t.nonce=-1;b.p.nonceCheck={expected:-1,latest:-1,pending:-1}}],
 ['missing_explicit_signing_export_flags','flags',b=>{delete b.t.hasSigningTrigger}],
 ['premature_rights_release_not_reverted','lock',b=>{b.e.lockRevertVerified=false}],
 ['stale_fork_block_hash','block',b=>{b.p.forkBlockHash='0x'+'00'.repeat(32)}],
 ['missing_candidate_specific_evidence','schema',b=>{delete b.p.attestations.candidateDigest},false],
 ['inconsistent_funding_or_drawdown_simulation','drawdown',b=>{b.e.drawdownSim.simulatedHealthFactor='1500000000000000000'}]
];
for(const [name,reason,mutate,rebind=true] of cases)test('negative: '+name,()=>{const b=baseline();mutate(b);if(rebind)bind(b);assert.throws(()=>verify(b.p,b.policy,b.e),{message:'FAIL_CLOSED: '+reason});});
for(const id of [636,640,'636','640','0x27c','0x280',636n,640n])test('frozen representation '+typeof id+' '+id,()=>{const b=baseline();b.t.decodedArgs.nested=[{pledgedTokens:[id]}];assert.throws(()=>verify(b.p,b.policy,b.e),{message:'FAIL_CLOSED: frozen'});});
