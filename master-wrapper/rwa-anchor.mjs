import { readFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { pathToFileURL } from 'node:url';
export const manifest = JSON.parse(await readFile(new URL('./rwa-manifest.json', import.meta.url), 'utf8'));
const word = n => BigInt(n).toString(16).padStart(64,'0');
const address = w => '0x'+w.slice(24).toLowerCase();
const words = hex => {
  if (!/^0x(?:[0-9a-f]{64})+$/i.test(hex)) throw Error('Malformed ABI response');
  return hex.slice(2).match(/.{64}/g);
};
const hash = value => createHash('sha256').update(JSON.stringify(value)).digest('hex');
export async function rpc(method, params) {
  if (!['eth_chainId','eth_blockNumber','eth_getBlockByNumber','eth_call'].includes(method)) throw Error('Read-only RPC');
  const endpoint = process.env.ALCHEMY_MAINNET_RPC_URL || process.env.MAINNET_RPC_URL || (process.env.ALCHEMY_API_KEY ? 'https://eth-mainnet.g.alchemy.com/v2/'+process.env.ALCHEMY_API_KEY : '');
  if (!endpoint) throw Error('Authenticated Alchemy RPC required');
  const url = new URL(endpoint);
  if (url.protocol !== 'https:' || url.hostname !== 'eth-mainnet.g.alchemy.com' || !/^\/v2\/[^/]+$/.test(url.pathname)) throw Error('Authenticated Alchemy Mainnet RPC required');
  const response = await fetch(url, {
    method:'POST', headers:{'Content-Type':'application/json'},
    body:JSON.stringify({jsonrpc:'2.0',id:1,method,params}), signal:AbortSignal.timeout(20000)
  });
  if (!response.ok) throw Error('RPC HTTP '+response.status);
  const body = await response.json();
  if (body.id !== 1 || body.error || body.result == null) throw Error('RPC read failed');
  return body.result;
}
export async function discover(read=rpc, m=manifest, now=()=>Math.floor(Date.now()/1000)) {
  if (m.website !== 'https://app.aave.com/' || m.chainId !== 1 || m.scope !== 'RWA_ANCHOR_ONLY') throw Error('Invalid anchor configuration');
  for (const key of ['owner','collection','rightsVault','deedAccount','whaleVault']) {
    if (!/^0x[0-9a-f]{40}$/i.test(m[key])) throw Error('Invalid manifest address: '+key);
  }
  if (BigInt(await read('eth_chainId',[]) ) !== 1n) throw Error('Wrong network');
  const block = await read('eth_blockNumber',[]);
  if (!/^0x[0-9a-f]+$/i.test(block)) throw Error('Invalid block');
  const header = await read('eth_getBlockByNumber',[block,false]);
  if (!header || header.number !== block || !/^0x[0-9a-f]{64}$/i.test(header.hash) || !/^0x[0-9a-f]+$/i.test(header.timestamp)) throw Error('Invalid block header');
  const age = now()-Number(BigInt(header.timestamp));
  if (!Number.isSafeInteger(age) || age < -30 || age > 300) throw Error('Stale or future block');
  const call = async (to,data) => words(await read('eth_call',[{to,data},block]));
  const owner = m.owner.toLowerCase();
  const tokens = await Promise.all(m.tokenIds.map(async id => ({id,owner:address((await call(m.collection,'0x6352211e'+word(id)))[0])})));
  const deedOwner = address((await call(m.deedAccount,'0x8da5cb5b'))[0]);
  const binding = await call(m.deedAccount,'0xfc0c546a');
  const vaultOwner = address((await call(m.rightsVault,'0x8da5cb5b'))[0]);
  const lock = await call(m.whaleVault,'0xd68f4dd1'+word(m.lockId));
  const offset = Number(BigInt('0x'+lock[0])/32n);
  if (!Number.isSafeInteger(offset) || offset < 7 || offset >= lock.length) throw Error('Invalid lock offset');
  const count = Number(BigInt('0x'+lock[offset]));
  if (count !== 2 || offset+count >= lock.length) throw Error('Unexpected lock token count');
  const ids = lock.slice(offset+1,offset+1+count).map(w=>Number(BigInt('0x'+w)));
  const faceWei = BigInt('0x'+lock[1]);
  const evidence = {
    block, blockHash:header.hash, blockTimestamp:header.timestamp, tokens, deedOwner, vaultOwner,
    binding:{chainId:Number(BigInt('0x'+binding[0])),collection:address(binding[1]),tokenId:Number(BigInt('0x'+binding[2]))},
    lock:{ids,faceWei:faceWei.toString(),active:BigInt('0x'+lock[5])===1n,expiry:BigInt('0x'+lock[4]).toString()}
  };
  const ownershipVerified = tokens.every(t=>t.owner===owner) && vaultOwner===owner;
  const deedVerified = deedOwner===owner && evidence.binding.chainId===1 && evidence.binding.collection===m.collection.toLowerCase() && evidence.binding.tokenId===636;
  const lockVerified = evidence.lock.active && (evidence.lock.expiry==='0' || BigInt(evidence.lock.expiry)>BigInt(header.timestamp)) && faceWei===BigInt(m.expectedFaceETH)*10n**18n && [...ids].sort().join(',')===[...m.tokenIds].sort().join(',');
  const end = await read('eth_getBlockByNumber',[block,false]);
  if (end?.hash !== header.hash) throw Error('Block changed during discovery');
  return {manifest:m,evidence,ownershipVerified,deedVerified,lockVerified,contractEvidenceVerified:ownershipVerified&&deedVerified&&lockVerified,manifestSha256:hash(m),evidenceSha256:hash({manifest:m,evidence}),appraisalVerified:false,aaveRecognitionVerified:false};
}
if (process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) {
  discover().then(result=>{console.log(JSON.stringify(result,null,2));if(!result.contractEvidenceVerified)process.exitCode=1;}).catch(e=>{console.error(e.message);process.exitCode=1;});
}
