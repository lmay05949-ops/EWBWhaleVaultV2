// Deterministic runtime bytecode SHA-256 verifier.
// SHA-256 is for bytecode/manifest hashes and is kept distinct from the
// Keccak-256 selectors/calldata in selectors.mjs and keccak.mjs.
//
// Solidity embeds constructor immutables in the deployed runtime, so a
// deployed EWBMintingRightsAuthority (owner/implementation/vault) or
// EWBUnmintedRightsVault (oracle) never has the template runtime hash on
// chain. The template runtime keeps those slots zero (recorded as
// immutableReferences in deploy/deed-runtime-hashes.json); the verifier zeroes
// exactly those ranges before comparing with the recorded template hash.
// Masking is only applied when the runtime length matches the recorded
// size, so a wrong-length or malformed bytecode still fails closed.

export const EXPECTED_RUNTIME_SHA256 = Object.freeze({
  EWBUnmintedDeedAccount: '0d477c83367357fcfb62c1a07809fe7a4957b32cc6997d7f40730c27e90a0544',
  EWBMintingRightsAuthority: '1b38a924df0e1355dcb05f0fff912c89316b63af4e2c6bd59b467c0e3d6b9ec7',
  EWBUnmintedRightsVault: '86a6388186181fee352e07b64dd9140cb240604013b2853468336b889a51fa1c',
});

export const EXPECTED_RUNTIME_BYTES = Object.freeze({
  EWBUnmintedDeedAccount: 6144,
  EWBMintingRightsAuthority: 16806,
  EWBUnmintedRightsVault: 5217,
});

export const IMMUTABLE_RANGES = Object.freeze({
  EWBUnmintedDeedAccount: Object.freeze([]),
  EWBMintingRightsAuthority: Object.freeze([
    [1332, 32], [1632, 32], [2183, 32], [2228, 32], [3490, 32],
    [4732, 32], [5112, 32], [6237, 32], [6287, 32], [6445, 32],
    [6884, 32], [7257, 32], [8069, 32], [8527, 32], [9669, 32],
    [9881, 32], [10843, 32], [10907, 32], [11368, 32], [11902, 32],
    [11959, 32], [12019, 32], [12883, 32], [12951, 32], [13008, 32],
    [13860, 32], [14341, 32],
  ]),
  EWBUnmintedRightsVault: Object.freeze([
    [571, 32],
    [1838, 32],
    [2679, 32],
  ]),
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

async function sha256HexOfBytes(bytes) {
  const digest = await crypto.subtle.digest('SHA-256', bytes);
  return Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, '0')).join('');
}

export async function sha256HexOfCode(codeHex) {
  const bytes = hexToBytes(codeHex);
  return { bytes: bytes.length, sha256: await sha256HexOfBytes(bytes) };
}

function maskImmutables(bytes, ranges) {
  const out = new Uint8Array(bytes);
  for (const [start, length] of ranges) {
    if (start < 0 || length <= 0 || start + length > out.length) continue;
    out.fill(0, start, start + length);
  }
  return out;
}

export async function verifyRuntime(name, codeHex, expectedSha256, expectedBytes) {
  if (typeof codeHex !== 'string' || codeHex === '0x' || codeHex === '') {
    return { name, status: 'not-deployed', bytes: 0, sha256: null, maskedSha256: null, expectedSha256: expectedSha256 || null, match: null, immutableRanges: 0 };
  }
  const bytes = hexToBytes(codeHex);
  const sha256 = await sha256HexOfBytes(bytes);
  const ranges = IMMUTABLE_RANGES[name] || [];
  const sizeOk = expectedBytes == null || bytes.length === expectedBytes;
  const maskedSha256 = ranges.length > 0 ? await sha256HexOfBytes(maskImmutables(bytes, ranges)) : null;
  let match = null;
  if (expectedSha256) {
    const comparable = ranges.length > 0 && sizeOk ? maskedSha256 : sha256;
    match = comparable === expectedSha256 && sizeOk;
  }
  return {
    name,
    status: expectedSha256 ? (match ? 'verified' : 'mismatch') : 'hash-recorded',
    bytes: bytes.length,
    sha256,
    maskedSha256,
    expectedSha256: expectedSha256 || null,
    expectedBytes: expectedBytes == null ? null : expectedBytes,
    immutableRanges: ranges.length,
    match,
  };
}
