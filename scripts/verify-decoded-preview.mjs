import {sha256Canonical as hash} from './canonical-digest.mjs';
const fail=x=>{throw Error('FAIL_CLOSED: '+x)};
const check=(v,x)=>{if(!v)fail(x)};
const keys=(o,s)=>check(o && Object.getPrototypeOf(o)===Object.prototype && Object.keys(o).sort().join(',')===s.split(' ').sort().join(','),'schema');
const ids=['154','253-259','292-299','370-430','456-458','494-528','685-703','729-736'];
const address=x=>typeof x==='string' && /^0x[0-9a-f]{40}$/i.test(x) && !/^0x0{40}$/i.test(x);
const same=(a,b)=>address(a)&&address(b)&&a.toLowerCase()===b.toLowerCase();
function frozen(v){if(Array.isArray(v))return v.some(frozen);if(v&&typeof v==='object')return Object.values(v).some(frozen);if(typeof v==='bigint'||typeof v==='number'&&Number.isSafeInteger(v)||typeof v==='string'&&/^(?:[0-9]+|0x[0-9a-f]+)$/i.test(v)){return [636n,640n].includes(BigInt(v));}return false;}
export function verifyDecodedPreviewStrict(p,policy,e){
 // This module deliberately cannot certify live evidence.
 check(process.env.PUBLISH_BATCH==='false' && policy.scope==='SYNTHETIC_UNIT_ONLY','scope');
 keys(p,'publishStatus chainId forkBlockNumber forkBlockHash lockDurationSeconds nonceCheck authority attestations candidates gateReceipts');
 check(p.publishStatus==='BLOCKED_DRY_RUN','publication');
 check(p.chainId===1&&Number.isSafeInteger(p.forkBlockNumber)&&p.forkBlockNumber===26727996&&p.forkBlockNumber===policy.approvedForkBlock&&p.forkBlockHash===policy.approvedForkBlockHash&&e.forkBlockHash===p.forkBlockHash,'block');
 check(p.lockDurationSeconds===63072000,'duration');
 check(Array.isArray(p.gateReceipts)&&p.gateReceipts.length===8,'receipts');
 for(const r of p.gateReceipts){keys(r,'id status');check(r.status==='PASS','receipts');}
 check(ids.every(id=>p.gateReceipts.filter(r=>r.id===id).length===1),'receipts');
 keys(p.nonceCheck,'expected latest pending');
 const n=p.nonceCheck.expected;
 check(Number.isSafeInteger(n)&&n>=0&&n===p.nonceCheck.latest&&n===p.nonceCheck.pending,'nonce');
 keys(p.authority,'lenderController scopeApproved');
 check(same(p.authority.lenderController,policy.pinnedLenderController)&&same(e.lenderController,policy.pinnedLenderController)&&p.authority.scopeApproved===true&&e.controllerCodeVerified===true,'controller');
 check(Array.isArray(p.candidates)&&p.candidates.length===1,'candidate');
 const t=p.candidates[0];
 check(t.hasExecutableExport===false&&t.hasSigningTrigger===false,'flags');
 keys(t,'nonce kind to selector decodedArgs hasExecutableExport hasSigningTrigger');
 check(t.nonce===n,'nonce');
 check(!frozen(t.decodedArgs),'frozen');
 if(t.kind==='CREATE_ACCOUNT'){
 keys(t.decodedArgs,'implementation collection chainId salt tokenId');
 const a=t.decodedArgs;
 check(same(t.to,policy.registry)&&t.selector==='0x8a54c52f'&&same(a.collection,policy.collection)&&a.chainId===1&&a.salt==='0x'+'00'.repeat(32)&&Number.isSafeInteger(a.tokenId)&&a.tokenId>=0&&a.tokenId===policy.tokenId&&policy.approvedImplementations.some(x=>same(x,a.implementation))&&e.implementationKeccakMatch===true,'registry');
 }else if(t.kind==='CLAIM_LIEN'){
 check(same(t.to,policy.boundAccount),'lien destination');
 fail('lien unsupported in synthetic verifier');
 }else fail('kind');
 check(e.lockRevertVerified===true,'lock');
 const s=e.drawdownSim;
 keys(s,'targetUsdc debtDeltaUsdc minHealthFactor simulatedHealthFactor fundingVerified');
 check(s.targetUsdc==='10000000000'&&s.debtDeltaUsdc===s.targetUsdc&&s.minHealthFactor==='2000000000000000000'&&typeof s.simulatedHealthFactor==='string'&&/^\d+$/.test(s.simulatedHealthFactor)&&BigInt(s.simulatedHealthFactor)>=2000000000000000000n&&s.fundingVerified===true,'drawdown');
 keys(p.attestations,'manifestSha256 candidateDigest');
 check(p.attestations.candidateDigest===hash(t)&&e.candidateDigest===hash(t),'candidate digest');
 check(p.attestations.manifestSha256===hash(e)&&policy.expectedRunnerDigest===hash(e),'manifest digest');
 return {status:'VERIFIED_SYNTHETIC_ONLY',scope:'SYNTHETIC_UNIT_ONLY',financialHold:true};
}
