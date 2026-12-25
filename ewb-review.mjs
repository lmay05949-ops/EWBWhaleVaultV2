export const ARTIFACT_SHA256 = '6435afc798d47daa60c9d33f932055c2c5a3faa955705c51825f2c81375d61df';
const COMMIT = 'c51c8f0d92b2c4898fca4eb6c22a50a898deeff9';
const WALLET = '0xc82a59594560a3010f336ebe2e9cc4794dcd46cf';

export async function verifyArtifact(bytes, cryptoApi = globalThis.crypto) {
  const hash = await cryptoApi.subtle.digest('SHA-256', bytes);
  const digest = Array.from(new Uint8Array(hash), byte => byte.toString(16).padStart(2, '0')).join('');
  if (digest !== ARTIFACT_SHA256) throw new Error('Artifact SHA-256 mismatch');
  const p = JSON.parse(new TextDecoder().decode(bytes));
  if (p.chainId !== 1 || p.fromAddress !== WALLET || p.to !== null ||
      p.value !== '0' || p.status !== 'HOLD_UNTESTED' || p.commit !== COMMIT ||
      typeof p.data !== 'string' || !/^0x(?:[0-9a-f]{2})+$/i.test(p.data)) {
    throw new Error('Artifact identity mismatch');
  }
  return p;
}

if (typeof document !== 'undefined') {
  (async () => {
    try {
      const response = await fetch('./unsigned-review.json', {cache: 'no-store'});
      if (!response.ok) throw new Error(`Artifact unavailable (HTTP ${response.status})`);
      const artifact = await verifyArtifact(await response.arrayBuffer());
      document.getElementById('artifact-status').textContent = 'Original artifact digest verified. Review only; no transaction is enabled.';
      document.getElementById('commit').textContent = artifact.commit;
      document.getElementById('digest').textContent = ARTIFACT_SHA256;
    } catch (error) {
      document.getElementById('artifact-status').textContent = `HOLD: ${error.message}`;
    }
  })();
}
