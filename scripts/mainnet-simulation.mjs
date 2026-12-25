import {readFile} from 'node:fs/promises';
import {webcrypto} from 'node:crypto';
import {reviewDeployment, verifyArtifact} from '../ewb-review.mjs';

const payload = await readFile(new URL('../unsigned-review.json', import.meta.url));
const artifact = await verifyArtifact(payload, webcrypto);
const result = await reviewDeployment(artifact);
console.log(JSON.stringify({
  chainId: 1,
  blockNumber: result.blockNumber,
  simulatedRuntimeBytes: (result.returnedCode.length - 2) / 2,
  estimatedGas: result.gas,
  estimatedGasCostWei: result.estimatedCostWei,
  sentTransaction: false
}, null, 2));
