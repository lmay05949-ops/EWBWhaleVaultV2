#!/usr/bin/env node
import fs from "node:fs";

const artifactPath = process.argv[2] ?? "artifacts/lien-queue-unsigned.json";
const raw = JSON.parse(fs.readFileSync(artifactPath, "utf8"));
const items = Array.isArray(raw) ? raw : raw.transactions ?? raw.items ?? [];

if (!Array.isArray(items) || items.length === 0) {
  console.error(`FAIL: ${artifactPath} has no transactions to validate.`);
  process.exit(1);
}

const seenNonces = new Map();
const errors = [];

const toBigInt = (v) => (typeof v === "bigint" ? v : BigInt(v));

for (const [i, tx] of items.entries()) {
  const label = `tx[${i}]`;

  // 1. Reject legacy gasPrice (including nested envelope/request objects).
  const hasGasPrice =
    tx.gasPrice !== undefined ||
    tx.tx?.gasPrice !== undefined ||
    tx.envelope?.gasPrice !== undefined;
  if (hasGasPrice) {
    errors.push(`${label}: gasPrice must not be present on EIP-1559 artifacts`);
  }

  // 2. Reject duplicate/colliding nonces.
  const nonceRaw = tx.nonce ?? tx.tx?.nonce ?? tx.envelope?.nonce;
  if (nonceRaw === undefined) {
    errors.push(`${label}: missing nonce`);
  } else {
    const nonce = toBigInt(nonceRaw).toString();
    if (seenNonces.has(nonce)) {
      errors.push(`${label}: nonce collision on ${nonce} (first seen at ${seenNonces.get(nonce)})`);
    } else {
      seenNonces.set(nonce, label);
    }
  }

  // 3. Enforce gasLimit >= 1.25x estimate (integer math: gasLimit * 4 >= estimate * 5).
  const estRaw = tx.estimatedGas ?? tx.estimate ?? tx.meta?.estimatedGas;
  const limitRaw = tx.gasLimit ?? tx.gas ?? tx.envelope?.gasLimit ?? tx.envelope?.gas;

  if (estRaw === undefined || limitRaw === undefined) {
    errors.push(`${label}: missing estimatedGas or gasLimit/gas`);
  } else {
    const est = toBigInt(estRaw);
    const limit = toBigInt(limitRaw);
    if (est <= 0n || limit * 4n < est * 5n) {
      errors.push(
        `${label}: gasLimit (${limit}) is under 1.25x estimate (${est})`
      );
    }
  }
}

if (errors.length > 0) {
  console.error(`FAIL (${artifactPath}):\n- ${errors.join("\n- ")}`);
  process.exit(1);
}

console.log(`PASS (${artifactPath}): validated ${items.length} envelopes.`);
