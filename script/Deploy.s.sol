// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {USD402} from "../src/USD402.sol";

/**
 * @title Deploy Script for USD402 using CREATE2
 * @notice Deploys the USD402 wrapper token contract with deterministic address
 * @dev Run with: forge script script/Deploy.s.sol:DeployScript --rpc-url <RPC_URL> --broadcast --verify
 * @dev Set SALT environment variable for custom salt (optional, defaults to keccak256("USD402_v1"))
 */
contract DeployScript is Script {
    // Foundry's Create2Deployer address (same across all chains)
    address constant CREATE2_DEPLOYER = 0x4e59b44847b379578588920cA78FbF26c0B4956C;

    /**
     * @notice Calculate the deployment address before deploying
     * @dev When using Foundry's `new Contract{salt: ...}()`, it uses the Create2Deployer
     * @param salt The salt used for CREATE2
     * @param owner The owner address
     * @param tokens Array of token addresses
     * @param decimals Array of token decimals
     * @return The predicted address
     */
    function computeAddress(
        bytes32 salt,
        address owner,
        address[3] memory tokens,
        uint8[3] memory decimals
    ) public pure returns (address) {
        bytes memory bytecode = abi.encodePacked(
            type(USD402).creationCode,
            abi.encode(owner, tokens, decimals)
        );
        bytes32 hash = keccak256(
            abi.encodePacked(
                bytes1(0xff),
                CREATE2_DEPLOYER,
                salt,
                keccak256(bytecode)
            )
        );
        return address(uint160(uint256(hash)));
    }

    function run() external returns (USD402) {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        // BNB Chain token addresses
        address[3] memory tokens = [
            0x8AC76a51cc950d9822D68b83fE1Ad97B32Cd580d, // USDC (18 decimals on BSC!)
            0x55d398326f99059fF775485246999027B3197955, // USDT (18 decimals on BSC!)
            0x8d0D000Ee44948FC98c9B98A4FA4921476f08B0d  // USD1
        ];
        uint8[3] memory decimals = [uint8(18), uint8(18), uint8(18)];

        // Get salt from environment or use default
        bytes32 salt;
        try vm.envBytes32("SALT") returns (bytes32 envSalt) {
            salt = envSalt;
            console.log("Using custom salt from environment");
        } catch {
            salt = keccak256("USD402_v1");
            console.log("Using default salt: keccak256('USD402_v1')");
        }

        // Predict the deployment address
        address predictedAddress = computeAddress(salt, deployer, tokens, decimals);
        console.log("Predicted deployment address:", predictedAddress);
        console.log("Deployer/Owner:", deployer);
        console.log("Create2Deployer:", CREATE2_DEPLOYER);
        console.log("Salt:", vm.toString(salt));

        vm.startBroadcast(deployerPrivateKey);

        // Deploy USD402 using CREATE2
        USD402 usd402 = new USD402{salt: salt}(deployer, tokens, decimals);

        // Verify the address matches prediction
        require(address(usd402) == predictedAddress, "Address mismatch!");

        console.log("\n=== Deployment Successful ===");
        console.log("USD402 deployed at:", address(usd402));
        console.log("Name:", usd402.name());
        console.log("Symbol:", usd402.symbol());
        console.log("Decimals:", usd402.decimals());
        console.log("Owner:", usd402.owner());
        console.log("Treasury:", usd402.treasury());
        console.log("Transfer Fee (BPS):", usd402.transferFeeBps());

        // Log supported tokens
        console.log("\n=== Supported Tokens ===");
        console.log("USDC:", tokens[0], "- 18 decimals");
        console.log("USDT:", tokens[1], "- 18 decimals");
        console.log("USD1:", tokens[2], "- 18 decimals");

        // Log EIP-712 info
        console.log("\n=== EIP-712 Info ===");
        console.log("DOMAIN_SEPARATOR:", vm.toString(usd402.DOMAIN_SEPARATOR()));

        vm.stopBroadcast();

        return usd402;
    }
}

/**
 * @title Predict Address Script
 * @notice Predict the deployment address without actually deploying
 * @dev Run with: forge script script/Deploy.s.sol:PredictAddressScript
 */
contract PredictAddressScript is Script {
    address constant CREATE2_DEPLOYER = 0x4e59b44847b379578588920cA78FbF26c0B4956C;

    function run() external view {
        address owner = vm.envAddress("OWNER_ADDRESS");

        // BNB Chain token addresses (same as in DeployScript)
        address[3] memory tokens = [
            0x8AC76a51cc950d9822D68b83fE1Ad97B32Cd580d, // USDC (18 decimals on BSC!)
            0x55d398326f99059fF775485246999027B3197955, // USDT (18 decimals on BSC!)
            0x8d0D000Ee44948FC98c9B98A4FA4921476f08B0d  // USD1
        ];
        uint8[3] memory decimals = [uint8(18), uint8(18), uint8(18)];

        bytes32 salt;
        try vm.envBytes32("SALT") returns (bytes32 envSalt) {
            salt = envSalt;
        } catch {
            salt = keccak256("USD402_v1");
        }

        bytes memory bytecode = abi.encodePacked(
            type(USD402).creationCode,
            abi.encode(owner, tokens, decimals)
        );
        bytes32 hash = keccak256(
            abi.encodePacked(
                bytes1(0xff),
                CREATE2_DEPLOYER,
                salt,
                keccak256(bytecode)
            )
        );
        address predictedAddress = address(uint160(uint256(hash)));

        console.log("=== Address Prediction ===");
        console.log("Owner:", owner);
        console.log("Create2Deployer:", CREATE2_DEPLOYER);
        console.log("Salt:", vm.toString(salt));
        console.log("Predicted Address:", predictedAddress);
        console.log("\nNOTE: Address changes if owner changes!");
        console.log("With same owner + same salt = same address on all EVM chains!");
    }
}
