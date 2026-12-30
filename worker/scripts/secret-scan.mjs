// Secret scan for the read-only Worker: no keys, URLs with embedded keys,
// private keys or wallet material in tracked Worker source.
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join, relative } from 'node:path';

const root = new URL('..', import.meta.url).pathname;
const skip = new Set(['node_modules', '.wrangler', 'dist']);
const rules = [
  { name: 'alchemy key embedded in URL', re: /alchemy\.com\/v2\/(?!\$|\{|<)[A-Za-z0-9_-]{8,}/i },
  { name: 'private key assignment', re: /(PRIVATE_KEY|privateKey|private_key|ADMIN_KEY|SECRET_KEY)\s*[:=]\s*['"]?(0x)?[0-9a-fA-F]{64}['"]?/ },
  { name: 'seed phrase assignment', re: /(MNEMONIC|SEED_PHRASE|seedPhrase)\s*[:=]\s*['"][^'"]{20,}/i },
  { name: 'bearer token literal', re: /Bearer\s+[A-Za-z0-9._-]{20,}/ },
];

function walk(dir) {
  for (const name of readdirSync(dir)) {
    if (skip.has(name)) continue;
    const path = join(dir, name);
    const st = statSync(path);
    if (st.isDirectory()) walk(path);
    else if (/\.(mjs|js|json|toml|md)$/.test(name)) check(path);
  }
}

const findings = [];
function check(path) {
  const text = readFileSync(path, 'utf8');
  for (const rule of rules) {
    const m = text.match(rule.re);
    if (m) findings.push({ file: relative(root, path), rule: rule.name, match: m[0].slice(0, 80) });
  }
}

walk(root);
if (findings.length) {
  for (const f of findings) console.error('SECRET_SCAN_FINDING ' + f.file + ' [' + f.rule + '] ' + f.match);
  process.exit(1);
}
console.log('PASS: worker secret scan found no keys, encoded RPC URLs, private keys or seed phrases');
