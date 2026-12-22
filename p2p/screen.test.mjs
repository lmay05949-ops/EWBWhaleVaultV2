import test from 'node:test';
import assert from 'node:assert/strict';
import {screen,ballet,usdc} from './screen.mjs';
const utc=date=>Date.parse(date+'T00:00:00Z')/1000;
const start=utc('2029-01-01');
const policy24={months:24,lockedAt:start,maxBps:500};
const q={chainId:1,currency:usdc,beneficiary:ballet,lender:'0x'+'1'.repeat(40),structure:'private-deed-only',ids:[9332,9246,8949],additionalSecurity:false,assetTransfer:false,approvals:false,upfrontPayment:false,expires:start+1,start,maturity:utc("2031-01-01"),net:'50000000000',totalDue:'55000000000'};
const run=(patch={},policy=policy24)=>screen({...q,...patch},policy,100);
test('unset cost',()=>assert.match(run({},{...policy24,maxBps:null}).status,/HOLD/));
test('exact boundary never auto accepts',()=>assert.equal(run().status,'MANUAL REVIEW ONLY'));
for(const [key,value] of Object.entries({net:'49999999999',totalDue:'55000000001',days:731,expires:100,ids:[9332,9246,8949,1],currency:ballet,chainId:2,beneficiary:usdc,structure:'PWN',approvals:true,assetTransfer:true,additionalSecurity:true,upfrontPayment:true,lender:ballet}))
 test('reject '+key,()=>assert.equal(run({[key]:value}).status,'REJECT'));
test('duration mismatch',()=>assert.equal(run({days:366}).status,'REJECT'));

test('reject 12 months',()=>assert.equal(run({maturity:utc('2030-01-01')}).status,'REJECT'));
test('leap year exceeds lock',()=>assert.match(run({start:utc('2026-12-22'),maturity:utc('2028-12-22')}).reason,/730/));
test('February 29 clamps to February 28',()=>{const d=utc('2028-02-29');assert.equal(run({start:d,maturity:utc('2030-02-28')},{...policy24,lockedAt:d}).status,'MANUAL REVIEW ONLY')});
test('one second short',()=>assert.equal(run({},{...policy24,lockedAt:start-1}).status,'REJECT'));
test('unknown lock',()=>assert.match(run({},{months:24}).status,/HOLD/));
test('old policy cannot override term',()=>assert.equal(run({},{days:730}).status,'REJECT'));
