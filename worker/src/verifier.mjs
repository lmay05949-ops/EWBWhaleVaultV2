// Deterministic runtime bytecode SHA-256 verifier.
// SHA-256 is for bytecode/manifest hashes and is kept distinct from the
// Keccak-256 selectors/calldata in selectors.mjs and keccak.mjs.

export const EXPECTED_RUNTIME_SHA256 = Object.freeze({
  EWBUnmintedDeedAccount: '0d477c83367357fcfb62c1a07809fe7a4957b32cc6997d7f40730c27e90a0544',
  EWBMintingRightsAuthority: '3586d02c152b0650e4524d77e6462670a44ce57e7fba5861aa40732a56539eea',
  EWBUnmintedRightsVault: 'ddcbe3cabcb0cca7d0a510f8a311e96115bf6126fe205f71b0754dd1f8dd626b',
});

export const EXPECTED_RUNTIME_BYTES = Object.freeze({
  EWBUnmintedDeedAccount: 6144,
  EWBMintingRightsAuthority: 15702,
  EWBUnmintedRightsVault: 4724,
});

export function hexToBytes(hex) {
  const clean = String(hex || '').replace(/^0x/, '');
  if (clean.length % 2 !== 0 || !/^[0-9a-fA-F]*$/.test(clean)) {
    throw new Error('malformed hex bytecode');
  }
  const out = new Uint8Array(clean.length / 2);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(clean.slice(i * 2, i * 2 + 2), 16);
  return out;
}

export async function sha256HexOfCode(codeHex) {
  const bytes = hexToBytes(codeHex);
  const digest = await crypto.subtle.digest('SHA-256', bytes);
  return {
    bytes: bytes.length,
    sha256: Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, '0')).join(''),
  };
}

export async function verifyRuntime(name, codeHex, expectedSha256, expectedBytes) {
  if (typeof codeHex !== 'string' || codeHex === '0x' || codeHex === '') {
    return { name, status: 'not-deployed', bytes: 0, sha256: null, expectedSha256: expectedSha256 || null, match: null };
  }
  const got = await sha256HexOfCode(codeHex);
  let match = null;
  if (expectedSha256) match = got.sha256 === expectedSha256 && (expectedBytes == null || got.bytes === expectedBytes);
  return {
    name,
    status: expectedSha256 ? (match ? 'verified' : 'mismatch') : 'hash-recorded',
    bytes: got.bytes,
    sha256: got.sha256,
    expectedSha256: expectedSha256 || null,
    expectedBytes: expectedBytes == null ? null : expectedBytes,
    match,
  };
}
