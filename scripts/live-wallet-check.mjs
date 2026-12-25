// Drives a deployed sign.html in iPhone WebKit and pairs a key-less test wallet over the real
// WalletConnect relay. The wallet rejects every transaction, so nothing is signed or broadcast.
import {readFileSync, mkdirSync} from 'node:fs';
import {createRequire} from 'node:module';
import assert from 'node:assert/strict';

const require = createRequire(`${process.env.HARNESS_DIR}/package.json`);
const {webkit, devices} = require('playwright');
const {SignClient} = require('@walletconnect/sign-client');

const url = process.env.TARGET_URL;
const method = process.env.WALLET_METHOD || 'eth_signTransaction';
const artifact = JSON.parse(readFileSync(new URL('../unsigned-review.json', import.meta.url)));
const out = 'live-check';
mkdirSync(out, {recursive: true});
const log = (...args) => console.log(...args);

const browser = await webkit.launch();
const page = await (await browser.newContext(devices['iPhone 13'])).newPage();
page.on('console', message => log('[console]', message.type(), message.text()));
page.on('pageerror', error => log('[pageerror]', error.message));
page.on('requestfailed', request => log('[requestfailed]', request.url().split('?')[0], request.failure()?.errorText));
page.on('response', response => response.status() >= 400 && log('[http]', response.status(), response.url().split('?')[0]));
page.on('websocket', socket => {
  log('[ws] open', socket.url().split('?')[0]);
  socket.on('close', () => log('[ws] close'));
  socket.on('socketerror', error => log('[ws] error', error));
});
page.on('dialog', dialog => dialog.accept());

const status = () => page.textContent('#rpc-status');
const findUri = () => page.evaluate(() => {
  const walk = root => {
    for (const node of root.querySelectorAll('*')) {
      for (const {value} of node.attributes) if (value.startsWith('wc:')) return value;
      const nested = node.shadowRoot && walk(node.shadowRoot);
      if (nested) return nested;
    }
  };
  return walk(document);
});
async function until(check, label, timeout = 45_000) {
  const end = Date.now() + timeout;
  for (;;) {
    const result = await check();
    if (result) return result;
    if (Date.now() > end) throw new Error(`Timed out: ${label}. Page status: ${await status()}`);
    await page.waitForTimeout(500);
  }
}

let failed = false;
try {
  await page.goto(`${url}?check=${Date.now()}`);
  await until(() => page.isEnabled('#connect-wallet'), 'Connect Ballet enabled');
  log('[status] before tap:', await status());
  await page.tap('#connect-wallet');
  await page.waitForTimeout(5000);
  await page.screenshot({path: `${out}/after-connect-${method}.png`});
  const uri = await until(async () => {
    const pairing = await findUri();
    if (pairing) return pairing;
    return /HOLD:/.test(await status()) ? 'error' : null;
  }, 'pairing URI or visible connection error', 35_000);
  if (uri === 'error') {
    throw new Error(`Wallet selection did not open: ${await status()}`);
  }
  log('[pairing] URI presented');

  const wallet = await SignClient.init({
    projectId: 'dd83e8154cb2207859f908450268a808',
    metadata: {name: 'EWB test wallet', description: 'Rejects all requests', url, icons: []}
  });
  let received;
  wallet.on('session_proposal', async ({id, params}) => {
    log('[wallet] session proposal', JSON.stringify([params.requiredNamespaces, params.optionalNamespaces]));
    await wallet.approve({id, namespaces: {eip155: {
      chains: ['eip155:1'], methods: [method], events: ['chainChanged', 'accountsChanged'],
      accounts: [`eip155:1:${artifact.fromAddress}`]
    }}});
  });
  wallet.on('session_request', async ({id, topic, params}) => {
    received = params.request;
    log('[wallet] received', received.method);
    await wallet.respond({topic, response: {id, jsonrpc: '2.0', error: {code: 5000, message: 'User rejected (test)'}}});
  });
  await wallet.pair({uri});

  await until(async () => /deployment simulated|HOLD/i.test(await status()), 'connection and simulation', 90_000);
  log('[status] connected:', await status());
  const button = method === 'eth_signTransaction' ? '#floating-sign' : '#broadcast-deployment';
  await until(() => page.isEnabled(button), `${button} enabled`);
  await page.screenshot({path: `${out}/ready-${method}.png`});
  await page.tap(button);
  await until(() => received, `${method} delivered to the wallet`);
  assert.equal(received.method, method);
  const [tx] = received.params;
  assert.equal(tx.data, artifact.data);
  assert.equal(tx.from.toLowerCase(), artifact.fromAddress.toLowerCase());
  assert.equal(tx.chainId, '0x1');
  assert.equal(tx.value, '0x0');
  assert.ok(BigInt(tx.gas) > 0n && /^0x[0-9a-f]+$/i.test(tx.nonce));
  await until(async () => /rejected/i.test(await status()), 'rejection shown on page');
  log('[PASS]', method, `gas=${tx.gas} nonce=${tx.nonce}`);
} catch (error) {
  failed = true;
  log('[FAIL]', error.message);
  await page.screenshot({path: `${out}/failure-${method}.png`, fullPage: true}).catch(() => {});
} finally {
  await browser.close();
}
process.exit(failed ? 1 : 0);
