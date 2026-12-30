// Offline Solidity selector helper: UTF-8 signature -> Keccak-256 -> first 4 bytes.
// selectorsVerified is derived from known-answer checks, never assigned by hand.

import { keccak256Hex } from './keccak.mjs';

export function selectorFor(signature) {
  if (typeof signature !== 'string' || signature.length === 0) {
    throw new Error('selector signature must be a non-empty string');
  }
  const hash = keccak256Hex(new TextEncoder().encode(signature));
  return '0x' + hash.slice(2, 10);
}

// Independent known answers for the selector helper. A failure here makes
// selectorsVerified false and the Worker reports it; it is never hardcoded true.
export const KNOWN_ANSWERS = Object.freeze([
  ['transfer(address,uint256)', '0xa9059cbb'],
  ['approve(address,uint256)', '0x095ea7b3'],
  ['balanceOf(address)', '0x70a08231'],
  ['totalSupply()', '0x18160ddd'],
  ['owner()', '0x8da5cb5b'],
  ['token()', '0xfc0c546a'],
  ['status()', '0x200d2ed2'],
  ['enforced(uint256)', '0x66a130e2'],
  ['deedStatus(uint256)', '0x628bc3d9'],
  ['boundAccountApproved(bytes32,uint256)', '0x4ce9bcb5'],
  ['isValidSignature(bytes32,bytes)', '0x1626ba7e'],
  ['getFloorPriceETH()', '0xdb71007e'],
  ['getTierFloorETH(uint8)', '0x97921cc6'],
  ['getETHUSDPrice()', '0xbf4b1990'],
  ['deedApprovalDigest(bytes32,uint256)', '0x74b3297b'],
  ['deedAuthority()', '0x7446afca'],
  ['deedSigner()', '0xa4c3e08b'],
  ['deedSignerRevoked()', '0x53b838d2'],
  ['whaleLockId()', '0x495cc56d'],
  ['oracleFloorEth()', '0x509891e8'],
  ['deedHash()', '0xd35dc6e5'],
  ['locked()', '0xcf309012'],
  ['vault()', '0xfbfa77cf'],
  ['implementation()', '0x5c60da1b'],
  ['controller()', '0xf77c4791'],
]);

const SIGNATURES = Object.freeze({
  account: 'account(address,bytes32,uint256,address,uint256)',
  balanceOf: 'balanceOf(address)',
  boundAccount: 'boundAccount(uint256)',
  boundAccountApproved: 'boundAccountApproved(bytes32,uint256)',
  chainlinkMaxAge: 'chainlinkMaxAge()',
  controller: 'controller()',
  manualFloorMaxAge: 'manualFloorMaxAge()',
  maxManualFloorNoTwap: 'maxManualFloorNoTwap()',
  twapSource: 'twapSource()',
  deedApprovalDigest: 'deedApprovalDigest(bytes32,uint256)',
  deedAuthority: 'deedAuthority()',
  deedHash: 'deedHash()',
  deedSigner: 'deedSigner()',
  deedSignerRevoked: 'deedSignerRevoked()',
  deedStatus: 'deedStatus(uint256)',
  enforced: 'enforced(uint256)',
  getETHUSDPrice: 'getETHUSDPrice()',
  getFloorPriceETH: 'getFloorPriceETH()',
  getLock: 'getLock(uint256)',
  getTierFloorETH: 'getTierFloorETH(uint8)',
  implementation: 'implementation()',
  isMintingRightLocked: 'isMintingRightLocked(uint256)',
  isValidSignature: 'isValidSignature(bytes32,bytes)',
  locked: 'locked()',
  manualFloorMaxAge: 'manualFloorMaxAge()',
  maxManualFloorNoTwap: 'maxManualFloorNoTwap()',
  oracle: 'oracle()',
  oracleFloorEth: 'oracleFloorEth()',
  owner: 'owner()',
  OWNER: 'OWNER()',
  status: 'status()',
  TIER_COUNT: 'TIER_COUNT()',
  token: 'token()',
  tokenIdToLockId: 'tokenIdToLockId(uint256)',
  tokenTiers: 'tokenTiers(uint256)',
  twapSource: 'twapSource()',
  vault: 'vault()',
  whaleLockId: 'whaleLockId()',
});

export const SELECTORS = Object.freeze(
  Object.fromEntries(Object.entries(SIGNATURES).map(([name, signature]) => [name, selectorFor(signature)])),
);

// Derived from a fresh known-answer verification run on every call.
export function verifySelectors() {
  const checks = KNOWN_ANSWERS.map(([signature, expected]) => {
    let actual = null;
    let error = null;
    try {
      actual = selectorFor(signature);
    } catch (e) {
      error = e && e.message ? e.message : String(e);
    }
    return { signature, expected, actual, pass: actual === expected, error };
  });
  return {
    verified: checks.length > 0 && checks.every((c) => c.pass === true),
    checks,
  };
}
