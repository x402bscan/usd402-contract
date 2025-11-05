// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {USD402} from "../src/USD402.sol";

/**
 * @title USD402Testable
 * @notice Testable version of USD402 that allows adding custom tokens for testing
 */
contract USD402Testable is USD402 {
    constructor(
        address initialOwner,
        address[3] memory tokens,
        uint8[3] memory decimals
    ) USD402(initialOwner, tokens, decimals) {}

    /**
     * @notice Add a token for testing purposes
     * @param token Address of the token to add
     * @param decimals Number of decimals the token uses
     */
    function addTokenForTesting(address token, uint8 decimals) external {
        require(!supportedTokens[token], "USD402: token already supported");
        require(decimals == 6 || decimals == 18, "USD402: only 6 or 18 decimals supported");
        supportedTokens[token] = true;
        tokenDecimals[token] = decimals;
    }

    /**
     * @notice Get the owner for testing purposes (expose internal owner)
     */
    function getOwner() external view returns (address) {
        return owner();
    }
}
