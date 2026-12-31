#!/usr/bin/env node
// Build the deployment evidence package from the compiled artifacts: real JSON
// ABIs, runtime bytecode files and deploy/deployment-evidence.json. Signs,
// deploys and broadcasts nothing; deployed fields stay null until a recorded
// live deployment fills them.

import { createHash } from 'node:crypto';
import { execSync } from 'node:child_process';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';

const CONTRACTS = [
  {
    name: 'EWBUnmintedDeedAccount',
    target: 'contracts/EWBUnmintedDeedAccount.sol:EWBUnmintedDeedAccount',
    sources: ['contracts/EWBUnmintedDeedAccount.sol', 'contracts/EWBTokenBoundAccount.sol'],
  },
  {
    name: 'EWBUnmintedRightsVault',
    target: 'contracts/EWBUnmintedRightsVault.sol:EWBUnmintedRightsVault',
    sources: ['contracts/EWBUnmintedRightsVault.sol'],
  },
  {
    name: 'EWBMintingRightsAuthority',
    target: 'contracts/EWBMintingRightsAuthority.sol:EWBMintingRightsAuthority',
    sources: ['contracts/EWBMintingRightsAuthority.sol'],
  },
  {
    name: 'EWBAaveDrawdownBridge',
    target: 'contracts/EWBAaveDrawdownBridge.sol:EWBAaveDrawdownBridge',
    sources: ['contracts/EWBAaveDrawdownBridge.sol'],
  },
];

function readHexFile(file) {
  const text = readFileSync(file, 'utf8').replace(/\s+/g, '');
  const bytes = Buffer.from(text.replace(/^0x/, ''), 'hex');
  return { bytes: bytes.length, sha256: createHash('sha256').update(bytes).digest('hex') };
}

function wrapHex(hex) {
  const text = hex.startsWith('0x') ? hex : '0x' + hex;
  const lines = [];
  for (let i = 0; i < text.length; i += 120) lines.push(text.slice(i, i + 120));
  return lines.join('\n') + '\n';
}

function main() {
  const hashes = JSON.parse(readFileSync('deploy/deed-runtime-hashes.json', 'utf8'));
  const verification = JSON.parse(readFileSync('deploy/verification/etherscan-package.json', 'utf8'));
  const verificationByName = Object.fromEntries(verification.contracts.map((c) => [c.name, c]));
  mkdirSync('deploy/verification/abi', { recursive: true });
  mkdirSync('deploy/runtime-bytecode', { recursive: true });
  const contracts = [];
  for (const contract of CONTRACTS) {
    const abi = execSync('forge inspect ' + contract.target + ' abi --json', { encoding: 'utf8' }).trim();
    if (!abi.startsWith('[')) throw new Error('forge inspect abi is not JSON for ' + contract.name);
    const abiFile = 'deploy/verification/abi/' + contract.name + '.json';
    writeFileSync(abiFile, abi + '\n');
    const runtimeFile = 'deploy/runtime-bytecode/' + contract.name + '.hex';
    const runtimeHex = execSync('forge inspect ' + contract.target + ' deployedBytecode', { encoding: 'utf8' }).trim();
    writeFileSync(runtimeFile, wrapHex(runtimeHex));
    const creationFile = 'deploy/creation-bytecode/' + contract.name + '.hex';
    const entry = verificationByName[contract.name];
    contracts.push({
      name: contract.name,
      sourceFiles: contract.sources,
      compiler: entry.compiler,
      creationBytecode: {
        file: creationFile,
        ...readHexFile(creationFile),
      },
      runtimeTemplateBytecode: {
        file: runtimeFile,
        ...readHexFile(runtimeFile),
      },
      abiFile,
      selectorTable: entry.abiFile,
      standardJsonInput: entry.standardJsonInput,
      constructorArguments: entry.constructorArguments,
      constructorArgsAbiEncoded: entry.constructorArgsAbiEncoded,
      predictedAddress: entry.predictedAddress,
      deployedAddress: null,
      deploymentTransactionHash: null,
      etherscanVerified: null,
      etherscanCodeUrl: null,
      etherscanReadUrl: null,
      etherscanWriteUrl: null,
    });
  }
  const evidence = {
    schema: 'ewb-deployment-evidence/v1',
    status: 'NOT_DEPLOYED',
    chainId: 1,
    owner: '0xc82A59594560A3010F336ebe2e9CC4794DCD46cf',
    financialStatus: 'HOLD_ACTIVE',
    statement:
      'No transaction has been broadcast. All deployed addresses, deployment transaction hashes, Etherscan verification results and eth_getCode readings are null until a signed deployment is recorded; nothing in this package claims a live deployment.',
    compiler: {
      solc: hashes.solc,
      optimizerRuns: hashes.optimizerRuns,
      evmVersion: hashes.evmVersion,
      viaIr: hashes.viaIr,
      bytecodeHash: 'ipfs',
    },
    unsignedDeploymentPayload: 'deploy/usdc-deed-unsigned-txs.json',
    signingInstructions: 'docs/EWB-Wrapper-Sign-Off.md',
    verificationGuide: 'docs/EWB-Production-Deployment-And-Verification.md',
    contracts,
    postDeploymentEvidenceRequired: [
      'Mainnet deployment transaction hash per contract',
      'Actual deployed contract address per contract',
      'Etherscan source-code verification result per contract',
      'Direct Etherscan Read Contract and Write Contract links',
      'Alchemy eth_getCode confirmation (bytes length) per deployed address',
      'Recorded live-deployment.json committed from the deployment run',
    ],
  };
  writeFileSync('deploy/deployment-evidence.json', JSON.stringify(evidence, null, 2) + '\n');
  console.log('wrote deploy/deployment-evidence.json and ' + CONTRACTS.length + ' JSON ABIs');
}

main();
