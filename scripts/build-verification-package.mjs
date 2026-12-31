#!/usr/bin/env node
// Build Etherscan Standard-Json verification inputs and the signing package
// manifest for the contracts deployed by the unsigned payloads. Reads sources
// and hashes; signs, deploys and broadcasts nothing.

import { createHash } from 'node:crypto';
import { execSync } from 'node:child_process';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';

const contracts = [
  {
    name: 'EWBUnmintedDeedAccount',
    sourcePath: 'contracts/EWBUnmintedDeedAccount.sol:EWBUnmintedDeedAccount',
    sources: ['contracts/EWBUnmintedDeedAccount.sol', 'contracts/EWBTokenBoundAccount.sol'],
    constructorArgs: [],
    predictedAddressKey: 'implementation',
  },
  {
    name: 'EWBUnmintedRightsVault',
    sourcePath: 'contracts/EWBUnmintedRightsVault.sol:EWBUnmintedRightsVault',
    sources: ['contracts/EWBUnmintedRightsVault.sol'],
    constructorArgs: [{ type: 'address', value: '0x5a82a37899219f58cBd21D7F1873554eb5A21bEe', note: 'oracle' }],
    predictedAddressKey: 'vault',
  },
  {
    name: 'EWBMintingRightsAuthority',
    sourcePath: 'contracts/EWBMintingRightsAuthority.sol:EWBMintingRightsAuthority',
    sources: ['contracts/EWBMintingRightsAuthority.sol'],
    constructorArgs: [
      { type: 'address', valueFromKey: 'implementation' },
      { type: 'address', valueFromKey: 'vault' },
    ],
    predictedAddressKey: 'authority',
  },
  {
    name: 'EWBAaveDrawdownBridge',
    sourcePath: 'contracts/EWBAaveDrawdownBridge.sol:EWBAaveDrawdownBridge',
    sources: ['contracts/EWBAaveDrawdownBridge.sol'],
    constructorArgs: [
      { type: 'address', value: '0xc82A59594560A3010F336ebe2e9CC4794DCD46cf', note: 'provider (Ballet default)' },
      { type: 'address', valueFromKey: 'implementation' },
      { type: 'address', valueFromKey: 'authority' },
    ],
    predictedAddressKey: 'bridge',
  },
  {
    name: 'EWBLienSettlementAdapter',
    sourcePath: 'contracts/EWBLienSettlementAdapter.sol:EWBLienSettlementAdapter',
    sources: ['contracts/EWBLienSettlementAdapter.sol'],
    constructorArgs: [{ type: 'address', value: '0xc82A59594560A3010F336ebe2e9CC4794DCD46cf', note: 'provider (Ballet default)' }],
    predictedAddressKey: 'adapter',
  },
];

function addressWord(address) {
  return '0'.repeat(24) + address.slice(2).toLowerCase();
}

function main() {
  const hashes = JSON.parse(readFileSync('deploy/deed-runtime-hashes.json', 'utf8'));
  const manifest = JSON.parse(readFileSync('deploy/deed-only-deployment-manifest.json', 'utf8'));
  const wethPayload = JSON.parse(readFileSync('deploy/weth-facility-unsigned-txs.json', 'utf8'));
  const predicted = {
    ...manifest.predictedAtNonce715,
    bridge: wethPayload.predicted.bridge,
  };
  mkdirSync('deploy/verification', { recursive: true });
  const entries = [];
  for (const contract of contracts) {
    const sources = {};
    for (const source of contract.sources) {
      sources[source] = { content: readFileSync(source, 'utf8') };
    }
    const standard = {
      language: 'Solidity',
      sources,
      settings: {
        optimizer: { enabled: true, runs: hashes.optimizerRuns },
        evmVersion: hashes.evmVersion,
        viaIR: hashes.viaIr,
        metadata: { bytecodeHash: 'ipfs' },
        outputSelection: {
          '*': {
            '*': [
              'abi',
              'evm.bytecode.object',
              'evm.deployedBytecode.object',
              'metadata',
              'evm.methodIdentifiers',
            ],
          },
        },
      },
    };
    const standardFile = 'deploy/verification/' + contract.name + '.standard.json';
    writeFileSync(standardFile, JSON.stringify(standard, null, 2) + '\n');
    const abiFile = 'deploy/verification/' + contract.name + '.abi.json';
    const abi = execSync('forge inspect ' + contract.sourcePath + ' abi', { encoding: 'utf8' }).trim();
    writeFileSync(abiFile, abi + '\n');

    const constructorArgs = contract.constructorArgs.map((arg) => {
      const value = arg.value || predicted[arg.valueFromKey];
      if (!value) throw new Error('missing constructor value for ' + contract.name);
      return { type: arg.type, value, note: arg.note || arg.valueFromKey };
    });
    let encodedArgs = '0x';
    for (const arg of constructorArgs) {
      if (arg.type !== 'address') throw new Error('unsupported constructor type for ' + contract.name);
      encodedArgs += addressWord(arg.value);
    }
    let hashesRecord = hashes.contracts[contract.name] || null;
    let creationBytes = hashesRecord ? hashesRecord.creationBytes : null;
    let creationSha256 = hashesRecord ? hashesRecord.creationSha256 : null;
    let runtimeBytes = hashesRecord ? hashesRecord.runtimeBytes : null;
    let runtimeSha256 = hashesRecord ? hashesRecord.runtimeSha256 : null;
    const creationFile = 'deploy/creation-bytecode/' + contract.name + '.hex';
    if (!hashesRecord && contract.name === 'EWBLienSettlementAdapter') {
      const bytecode = execSync('forge inspect ' + contract.sourcePath + ' bytecode', { encoding: 'utf8' }).trim();
      const runtime = execSync('forge inspect ' + contract.sourcePath + ' deployedBytecode', { encoding: 'utf8' }).trim();
      const wrappedHex = bytecode.startsWith('0x') ? bytecode : '0x' + bytecode;
      const lines = [];
      for (let i = 0; i < wrappedHex.length; i += 120) lines.push(wrappedHex.slice(i, i + 120));
      writeFileSync(creationFile, lines.join('\n') + '\n');
      const cbytes = Buffer.from(wrappedHex.slice(2), 'hex');
      const rbytes = Buffer.from(runtime.replace(/^0x/, ''), 'hex');
      creationBytes = cbytes.length;
      creationSha256 = createHash('sha256').update(cbytes).digest('hex');
      runtimeBytes = rbytes.length;
      runtimeSha256 = createHash('sha256').update(rbytes).digest('hex');
    } else if (!hashesRecord) {
      const raw = readFileSync(creationFile, 'utf8').replace(/\s+/g, '');
      const bytes = Buffer.from(raw.replace(/^0x/, ''), 'hex');
      creationBytes = bytes.length;
      creationSha256 = createHash('sha256').update(bytes).digest('hex');
      runtimeBytes = wethPayload.predicted.bridgeRuntimeBytes;
      runtimeSha256 = wethPayload.predicted.bridgeRuntimeSha256;
    }
    entries.push({
      name: contract.name,
      standardJsonInput: standardFile,
      abiFile,
      compiler: { solc: hashes.solc, optimizerRuns: hashes.optimizerRuns, evmVersion: hashes.evmVersion, viaIr: hashes.viaIr, bytecodeHash: 'ipfs' },
      creationBytecodeFile: creationFile,
      creationBytes,
      creationSha256,
      runtimeBytes,
      runtimeSha256,
      constructorArguments: constructorArgs,
      constructorArgsAbiEncoded: encodedArgs,
      predictedAddress: predicted[contract.predictedAddressKey] || null,
      etherscanVerificationMethod: 'Solidity (Standard-Json-Input)',
      etherscanUrl: 'https://etherscan.io/verifyContract',
    });
  }
  const packageManifest = {
    schema: 'ewb-etherscan-verification-package/v1',
    status: 'HOLD_ACTIVE',
    chainId: 1,
    settlementBeneficiary: '0xc82A59594560A3010F336ebe2e9CC4794DCD46cf',
    signingMode: 'ETHERSCAN_ONLY — owner signs each transaction in the Etherscan UI with their own wallet; no private key or seed phrase is stored or requested; nothing is signed or broadcast by the agent',
    payloads: {
      deedOnly: 'deploy/deed-only-unsigned-txs.json',
      wethFacility: 'deploy/weth-facility-unsigned-txs.json',
      usdc100k: 'deploy/usdc-100k-unsigned-txs.json',
      minimalEtherscan: 'deploy/minimal-etherscan-unsigned-txs.json',
      wrapperSignOff: 'deploy/usdc-deed-unsigned-txs.json',
    },
    signOnlySets: [
      {
        set: 1,
        name: 'Deed-only activation',
        file: 'deploy/deed-only-unsigned-txs.json',
        transactions: 15,
        signOnly: 'ETHERSCAN_ONLY',
        note: 'implementation, vault, authority, ERC-6551 accounts, deed approvals, bind; no borrowing',
      },
      {
        set: 2,
        name: 'WETH facility leverage loop',
        file: 'deploy/weth-facility-unsigned-txs.json',
        transactions: 28,
        signOnly: 'ETHERSCAN_ONLY',
        note: 'extends set 1 with EWBAaveDrawdownBridge, recorder, bounded WETH supply/delegation and four gated draw/resupply tranches (nonces 715-742)',
      },
      {
        set: 3,
        name: '100,000 USDC direct Aave draw (minimum functioning)',
        file: 'deploy/minimal-etherscan-unsigned-txs.json',
        transactions: 4,
        signOnly: 'ETHERSCAN_ONLY',
        note: 'no custom contract: bounded WETH approve, supply 160 WETH, setUserEMode(0), borrow 100000000000 USDC to Ballet; separate from sets 1-2; 500k USDC template stays quarantined',
      },
      {
        set: 4,
        name: 'Wrapper sign-off: delegator-delegatee WETH to USDC',
        file: 'deploy/usdc-deed-unsigned-txs.json',
        transactions: 25,
        signOnly: 'ETHERSCAN_ONLY',
        note: 'Ballet nonces 715-739: deed stack, EWBAaveDrawdownBridge wrapper at nonce 730 with the delegator as immutable provider, setRecorder, facility/lifetime caps 315 WETH, then staged drawUSDC 10,000 / 100,000 / 400,000 USDC minimums (6.18 / 61.74 / 246.94 WETH) swapped and settled to Ballet; the delegator signs its own 4 setup calls (approve, supply 800 WETH, E-Mode 0, approveDelegation 315 WETH) before step 21; rebuild with PROVIDER=0x... once the delegator address is fixed',
      },
    ],
    guide: 'docs/EWB-Etherscan-Sign-Only-Package.md',
    wrapperSignOffGuide: 'docs/EWB-Wrapper-Sign-Off.md',
    contracts: entries,
  };
  writeFileSync('deploy/verification/etherscan-package.json', JSON.stringify(packageManifest, null, 2) + '\n');
  console.log('wrote deploy/verification package for ' + entries.length + ' contracts');
}

main();
