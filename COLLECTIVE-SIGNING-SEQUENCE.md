# Collective escrow signing sequence — NOT SIGNABLE YET

Chain 1. Owner/beneficiary 0xc82A59594560A3010F336ebe2e9CC4794DCD46cf.
Rights 9332 (315 ETH), 9246 (315 ETH), 8949 (22 ETH). Term 730 days from each binding.
Feed 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419.
No borrowing, liquidation, NFT transfer or approval.

1. Compile and fork-test patched account, fresh oracle, lifecycle vault and collective gate. Verify exact bytecode and owner.
2. Deploy implementation, oracle and vault with verified constructor arguments. Record receipts and addresses. Set tier floors 0=315 ether, 1=22 ether; assign rights tiers [0,0,1]. Record fresh feed round and timestamp.
3. Verify NFT ownership and canonical ERC-6551 account addresses; create missing accounts and verify deployed code and binding. Read actual native collateral. STOP if any collateral is missing; no automatic funding or simulated balance counts as a deposit.
4. For each right, owner signs account.setLien(vault,face), vault.reserveRight(tier,purpose,expiry), then vault.bindRight(actualLockId,rightId). Simulate each transaction and obtain receipt before advancing. Verify lien controller, amount and expiry. These are separate owner transactions, not an atomic batch.
5. Deploy collective gate with actual vault address. Verify confirmed() and confirmedFaceUSD() at a recorded block. STOP on any failed check.
6. Dedicated USDC escrow and token integration remain unfinished. Do not issue the existing standalone Atomic token or count the same reserve twice. No instrument issuance until reciprocal escrow linkage and collective gate are implemented and tested.
7. For each verified transaction show chain, from, to, value, calldata, nonce, fees, simulation and Etherscan contract write page when verified. No signing request until the actual addresses and calldata are established.

Current state: source preparation only. No live receipts, no verified deployment addresses, no confirmed collateral. Existing preview payload is obsolete for this route. Do not sign it.
