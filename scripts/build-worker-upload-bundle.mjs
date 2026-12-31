#!/usr/bin/env node
// Packs the adapter-deploy Worker modules as base64 JSON so the Worker can be
// uploaded through the Cloudflare API without a local shell. Read-only: reads
// adapter-deploy/src and writes deploy/worker-upload-bundle.json.

import { readFileSync, writeFileSync } from 'node:fs';

const files = {
  'src/worker.mjs': 'adapter-deploy/src/worker.mjs',
  'src/keccak.mjs': 'adapter-deploy/src/keccak.mjs',
  'src/adapter-bytecode.mjs': 'adapter-deploy/src/adapter-bytecode.mjs',
};

const bundle = {
  schema: 'ewb-worker-upload-bundle/v1',
  name: 'ewb-adapter-deploy',
  mainModule: 'src/worker.mjs',
  compatibilityDate: '2026-12-01',
  modules: {},
};

for (const [name, path] of Object.entries(files)) {
  bundle.modules[name] = readFileSync(path).toString('base64');
}

writeFileSync('deploy/worker-upload-bundle.json', JSON.stringify(bundle, null, 2) + '\n');
console.log('worker upload bundle: ' + Object.keys(bundle.modules).length + ' modules');
