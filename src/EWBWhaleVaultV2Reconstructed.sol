// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/**
 * @title EWBWhaleVaultV2 (RECONSTRUCTION)
 * @notice RECONSTRUCTED SOURCE ONLY — not the original compiled source. No
 *         original source is published on Etherscan or Sourcify, and none is in
 *         lmay05949-ops/EWBWhaleVaultV2 at this commit. Solidity's CBOR
 *         metadata hash embeds the source hashes and compiler settings, so this
 *         source cannot reproduce the deployed metadata hash
 *         (0x4d6e9ed0…87f7) unless the original source is recovered.
 *
 * @dev Known mismatches with the deployed code at
 *      0x7B9fe9a6965F6b4878821eE2bBeE84C641639A08, read 2026-12-14 — see
 *      ../SELECTORS.md for all 52 dispatcher entries:
 *
 *      1. owner is not msg.sender and not transferable: the runtime code
 *         returns a PUSH20 constant (0xc82a59594560a3010f336ebe2e9cc4794dcd46cf)
 *         for owner(), and the dispatcher has no transferOwnership(address)
 *         selector (0xf2fde38b).
 *      2. pause is pause() / unpause() (0x8456cb59 / 0x3f4ba83a), not one
 *         setPaused(bool), and paused() is 0x5c975abb.
 *      3. the errors in this file (Unauthorized, InvalidAddress, ContractPaused)
 *         and the events besides OwnershipTransferred are this reconstruction's,
 *         not the verified 0x7048… interface's error and event set.
 *      4. setOracle, setPaused and transferOwnership are placeholders until the
 *         remaining 42 selectors in SELECTORS.md are resolved; none of them is a
 *         claim that the deployed contract has those functions.
 *
 *      Keep the header above the licence text if this file is edited: it is the
 *      difference between a labelled reconstruction and an invented original.
 */
contract EWBWhaleVaultV2Reconstructed {
    address public owner;
    address public oracle;
    bool public paused;

    error Unauthorized();
    error InvalidAddress();
    error ContractPaused();

    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event OracleUpdated(address indexed previousOracle, address indexed newOracle);
    event PausedStateChanged(bool paused);

    modifier onlyOwner() {
        if (msg.sender != owner) revert Unauthorized();
        _;
    }

    modifier whenNotPaused() {
        if (paused) revert ContractPaused();
        _;
    }

    /**
     * @notice Matches constructor(_oracle) observed from the creation bytecode
     *         (constructor argument 0x5A82A37899219f58cBd21D7F1873554eb5A21bEe).
     * @dev The original constructor's owner is read from the creation code as the
     *      constant 0xc82a59594560a3010f336ebe2e9cc4794dcd46cf, not msg.sender;
     *      this is noted here and left as the reconstruction's own choice.
     */
    constructor(address _oracle) {
        if (_oracle == address(0)) revert InvalidAddress();
        owner = msg.sender;
        oracle = _oracle;
        paused = false;

        emit OwnershipTransferred(address(0), msg.sender);
        emit OracleUpdated(address(0), _oracle);
    }

    function setOracle(address _newOracle) external onlyOwner {
        if (_newOracle == address(0)) revert InvalidAddress();
        address previous = oracle;
        oracle = _newOracle;
        emit OracleUpdated(previous, _newOracle);
    }

    function setPaused(bool _paused) external onlyOwner {
        paused = _paused;
        emit PausedStateChanged(_paused);
    }

    function transferOwnership(address _newOwner) external onlyOwner {
        if (_newOwner == address(0)) revert InvalidAddress();
        address previous = owner;
        owner = _newOwner;
        emit OwnershipTransferred(previous, _newOwner);
    }
}
