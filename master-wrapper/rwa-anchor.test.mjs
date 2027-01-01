import test from 'node:test';
import assert from 'node:assert/strict';
import {discover as discoverRaw,manifest,rpc} from './rwa-anchor.mjs';
const discover=(read,m=manifest)=>discoverRaw(read,m,()=>256);
const w=n=>BigInt(n).toString(16).padStart(64,'0');
const a=s=>s.slice(2).padStart(64,'0');
function mock({wrongOwner=false,wrongChain=false,inactive=false,expired=false,badBinding=false,malformed=false}={}) {
 return async (method,params)=>{
  if(method==='eth_chainId')return wrongChain?'0x2':'0x1';
  if(method==='eth_blockNumber')return '0x123';
  if(method==='eth_getBlockByNumber')return {number:'0x123',hash:'0x'+'ab'.repeat(32),timestamp:'0x100'};
  assert.equal(method,'eth_call');assert.equal(params[1],'0x123');
  const {data}=params[0];
  if(malformed)return '0x12';
  if(data.startsWith('0x6352211e'))return '0x'+a(wrongOwner?'0x0000000000000000000000000000000000000001':manifest.owner);
  if(data==='0x8da5cb5b')return '0x'+a(manifest.owner);
  if(data==='0xfc0c546a')return '0x'+w(1)+a(manifest.collection)+w(badBinding?640:636);
  if(data.startsWith('0xd68f4dd1'))return '0x'+[224n,630n*10n**18n,0n,1n,expired?255n:0n,inactive?0n:1n,320n,2n,636n,640n,0n].map(w).join('');
  throw Error('Unexpected RPC call');
 };
}
test('Ballet discovery needs no balance, wallet connection or signing RPC',async()=>{
 const r=await discover(mock());assert.equal(r.contractEvidenceVerified,true);
 assert.equal(r.evidence.lock.expiry,'0');assert.equal(r.aaveRecognitionVerified,false);
 assert.equal(r.appraisalVerified,false);assert.match(r.evidenceSha256,/^[a-f0-9]{64}$/);
});
test('ownership mismatch remains visible',async()=>assert.equal((await discover(mock({wrongOwner:true}))).contractEvidenceVerified,false));
test('inactive lock fails verification',async()=>assert.equal((await discover(mock({inactive:true}))).lockVerified,false));
test('wrong chain rejected',async()=>assert.rejects(discover(mock({wrongChain:true})),/Wrong network/));
test('official website required',async()=>assert.rejects(discover(mock(),{...manifest,website:''}),/Invalid anchor/));
test('write RPC forbidden',async()=>assert.rejects(rpc('eth_sendTransaction',[]),/Read-only/));

test('expired lock fails at block timestamp',async()=>assert.equal((await discover(mock({expired:true}))).lockVerified,false));
test('wrong deed binding fails',async()=>assert.equal((await discover(mock({badBinding:true}))).deedVerified,false));
test('malformed ABI fails',async()=>assert.rejects(discover(mock({malformed:true})),/Malformed ABI/));

test('malformed manifest address rejected before RPC',async()=>assert.rejects(discover(()=>{throw Error('unexpected RPC')},{...manifest,whaleVault:'0x123'}),/Invalid manifest address/));
test('stale block rejected',async()=>assert.rejects(discoverRaw(mock(),manifest,()=>1000),/Stale or future block/));
