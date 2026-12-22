import test from 'node:test';
import assert from 'node:assert/strict';
import {screen,ballet,usdc} from './screen.mjs';
const q={chainId:1,currency:usdc,beneficiary:ballet,lender:'0x'+'1'.repeat(40),structure:'private-deed-only',ids:[9332,9246,8949],additionalSecurity:false,assetTransfer:false,approvals:false,upfrontPayment:false,expires:101,days:365,net:'50000000000',totalDue:'55000000000'};
const run=(patch={},policy={days:365,maxBps:1000})=>screen({...q,...patch},policy,100);
test('no assumed cost or term',()=>assert.match(run({},{}).status,/HOLD/));
test('exact boundary never auto accepts',()=>assert.equal(run().status,'MANUAL REVIEW ONLY'));
for(const [key,value] of Object.entries({net:'49999999999',totalDue:'55000000001',days:731,expires:100,ids:[9332,9246,8949,1],currency:ballet,chainId:2,beneficiary:usdc,structure:'PWN',approvals:true,assetTransfer:true,additionalSecurity:true,upfrontPayment:true,lender:ballet}))
 test('reject '+key,()=>assert.equal(run({[key]:value}).status,'REJECT'));
test('duration mismatch',()=>assert.equal(run({days:366}).status,'REJECT'));
