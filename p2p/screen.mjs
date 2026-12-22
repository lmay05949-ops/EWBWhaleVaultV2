// Offline borrower-side screening only. No RPC, wallet, signing or broadcast.
import {readFileSync,watchFile} from 'node:fs';
import {pathToFileURL} from 'node:url';
export const ballet='0xc82a59594560a3010f336ebe2e9cc4794dcd46cf';
export const usdc='0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48';
const target=50000n*1000000n;
const uint=x=>typeof x==='string' && /^(0|[1-9][0-9]{0,77})$/.test(x);
const eq=(a,b)=>typeof a==='string' && a.toLowerCase()===b;
const address=a=>typeof a==='string' && /^0x[0-9a-f]{40}$/i.test(a) && !/^0x0{40}$/i.test(a);
const positive=x=>Number.isSafeInteger(x)&&x>0;
export function screen(q,policy={},now=Math.floor(Date.now()/1000)){
  const reject=reason=>({status:'REJECT',reason});
  if(q?.chainId!==1||!eq(q.currency,usdc)||!eq(q.beneficiary,ballet)) return reject('Network, USDC or recipient mismatch');
  if(!address(q.lender)||eq(q.lender,ballet)) return reject('Independent funding address required');
  if(q.structure!=='private-deed-only'||JSON.stringify(q.ids)!=='[9332,9246,8949]'||
     q.additionalSecurity!==false||q.assetTransfer!==false||q.approvals!==false||q.upfrontPayment!==false)
     return reject('Only the three deeds, without transfers, approvals, deposits or advance payment');
  if(!positive(q.expires)||now>=q.expires) return reject('Expired quote');
  if(policy?.months!==24 || policy.days!=null) return reject('Use the 24-month policy');
  if(!positive(q.start)||q.start<now||!positive(q.maturity)) return reject('Missing or invalid funding and maturity dates');
  // UTC anniversary. Clamp a February 29 start to February 28 in a non-leap year.
  const end=new Date(q.start*1000);
  const month=end.getUTCMonth();
  end.setUTCFullYear(end.getUTCFullYear()+2);
  if(end.getUTCMonth()!==month) end.setUTCDate(0);
  if(q.maturity!==end.getTime()/1000) return reject('Require exactly 24 calendar months');
  const days=(q.maturity-q.start)/86400;
  if(q.days!=null&&q.days!==days) return reject('Inconsistent day count');
  if(days>730) return reject('24 months exceeds the 730-day lock');
  if(!positive(policy.lockedAt)) return {status:'HOLD: missing lock timestamp'};
  if(policy.lockedAt>q.start||q.maturity>policy.lockedAt+730*86400) return reject('Outside lock window');
  if(!uint(q.net)||BigInt(q.net)!==target||!uint(q.totalDue)||BigInt(q.totalDue)<target)
     return reject('Require 50,000 USDC net and a single fixed all-in repayment');
  const cost=BigInt(q.totalDue)-target;
  const numerator=cost*365n*10000n, denominator=target*BigInt(days);
  const annualBps=(numerator+denominator-1n)/denominator;
  const result={costMicroUSDC:String(cost),simpleAnnualCostBpsRoundedUp:String(annualBps)};
  if(policy.maxBps!=null&&(!Number.isSafeInteger(policy.maxBps)||policy.maxBps<0||annualBps>BigInt(policy.maxBps))) return reject('Annual cost limit');
  return {...result,status:policy.maxBps==null?'HOLD: missing annual cost limit':'MANUAL REVIEW ONLY'};
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
 const file=process.argv[2];
 if(!file) throw Error('Supply a local private JSON file');
 function run(){
  try{
   const {policy,quotes}=JSON.parse(readFileSync(file,'utf8'));
   if(!Array.isArray(quotes)) throw Error();
   console.log(new Date().toISOString(),'50,000 USDC net over 24 calendar months. Execution disabled. Funding, deed rights and signatures unverified.');
   console.table(quotes.map(q=>screen(q,policy)));
   if(!quotes.length) console.log('No offers supplied.');
  }catch{console.error('HOLD: unreadable quote file. Discard prior results.');process.exitCode=1;}
 }
 run();
 if(process.argv.includes('--watch')){watchFile(file,{interval:2000},run);setInterval(run,60000);}
}
