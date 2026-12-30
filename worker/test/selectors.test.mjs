import test from 'node:test';
import assert from 'node:assert/strict';
import { KNOWN_ANSWERS, SELECTORS, selectorFor, verifySelectors } from '../src/selectors.mjs';

test('selector helpers match independent known answers', () => {
  const result = verifySelectors();
  assert.equal(result.verified, true);
  assert.equal(result.checks.length, KNOWN_ANSWERS.length);
  for (const check of result.checks) assert.equal(check.pass, true, check.signature);
});

test('exact selector values for the deed calls are fixed', () => {
  assert.equal(selectorFor('transfer(address,uint256)'), '0xa9059cbb');
  assert.equal(selectorFor('approve(address,uint256)'), '0x095ea7b3');
  assert.equal(SELECTORS.owner, '0x8da5cb5b');
  assert.equal(SELECTORS.token, '0xfc0c546a');
  assert.equal(SELECTORS.status, '0x200d2ed2');
  assert.equal(SELECTORS.enforced, '0x66a130e2');
  assert.equal(SELECTORS.deedStatus, '0x628bc3d9');
  assert.equal(SELECTORS.boundAccountApproved, '0x4ce9bcb5');
  assert.equal(SELECTORS.getFloorPriceETH, '0xdb71007e');
  assert.equal(SELECTORS.getTierFloorETH, '0x97921cc6');
  assert.equal(SELECTORS.oracleFloorEth, '0x509891e8');
  assert.equal(SELECTORS.deedAuthority, '0x7446afca');
  assert.equal(SELECTORS.deedSigner, '0xa4c3e08b');
});

test('selectorsVerified is derived from verification results', () => {
  const result = verifySelectors();
  assert.equal(typeof result.verified, 'boolean');
  assert.equal(result.verified, result.checks.every((c) => c.pass === true));
  result.checks[0].pass = false;
  const recomputed = verifySelectors();
  assert.equal(recomputed.verified, true);
});

test('selectorFor rejects empty signatures', () => {
  assert.throws(() => selectorFor(''));
  assert.throws(() => selectorFor(null));
});
