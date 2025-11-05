# USD402 Deployment Guide

This guide explains how to deploy the USD402 contract using CREATE2 for deterministic addresses.

## Prerequisites

1. Install Foundry (if not already installed):
```bash
curl -L https://foundry.paradigm.xyz | bash
foundryup
```

2. Set up environment variables:
```bash
cp .env.example .env
# Edit .env with your private key and RPC URLs
```

## Deployment Methods

### Method 1: Deploy with Default Salt

This uses `keccak256("USD402_v1")` as the salt:

```bash
# On BNB Chain Testnet
forge script script/Deploy.s.sol:DeployScript \
  --rpc-url $BNB_TESTNET_RPC \
  --broadcast \
  --verify \
  --etherscan-api-key $BSCSCAN_API_KEY

# On BNB Chain Mainnet
forge script script/Deploy.s.sol:DeployScript \
  --rpc-url $BNB_MAINNET_RPC \
  --broadcast \
  --verify \
  --etherscan-api-key $BSCSCAN_API_KEY
```

### Method 2: Deploy with Custom Salt

Use a custom salt for different deployment addresses:

```bash
# Set custom salt in .env
SALT=0x1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef

# Deploy
forge script script/Deploy.s.sol:DeployScript \
  --rpc-url $BNB_MAINNET_RPC \
  --broadcast \
  --verify \
  --etherscan-api-key $BSCSCAN_API_KEY
```

### Method 3: Predict Address Before Deployment

Predict the deployment address without actually deploying:

```bash
# Set deployer address in .env
DEPLOYER_ADDRESS=0xYourDeployerAddress

# Run prediction script
forge script script/Deploy.s.sol:PredictAddressScript
```

## Benefits of CREATE2

1. **Deterministic Addresses**: Same deployer + same salt = same address across all EVM chains
2. **Pre-computation**: Know the contract address before deployment
3. **Cross-chain Consistency**: Deploy to the same address on multiple chains
4. **Vanity Addresses**: Use different salts to generate addresses with specific patterns

## Deployment Output

The deployment script will output:

```
Predicted deployment address: 0x...
Deployer: 0x...
Salt: 0x...

=== Deployment Successful ===
USD402 deployed at: 0x...
Name: USD402
Symbol: USD402
Decimals: 18
Owner: 0x...
Treasury: 0x...
Transfer Fee (BPS): 0

=== Supported Tokens ===
USDC: 0x8AC76a51cc950d9822D68b83fE1Ad97B32Cd580d - 6 decimals
USDT: 0x55d398326f99059fF775485246999027B3197955 - 6 decimals
USD1: 0x8d0D000Ee44948FC98c9B98A4FA4921476f08B0d - 18 decimals

=== EIP-712 Info ===
DOMAIN_SEPARATOR: 0x...
```

## Post-Deployment Configuration

After deployment, you may want to:

1. **Set Treasury Address** (if different from deployer):
```bash
cast send <USD402_ADDRESS> "setTreasury(address)" <TREASURY_ADDRESS> \
  --rpc-url $BNB_MAINNET_RPC \
  --private-key $PRIVATE_KEY
```

2. **Set Transfer Fee** (in basis points, e.g., 100 = 1%):
```bash
cast send <USD402_ADDRESS> "setTransferFee(uint256)" 100 \
  --rpc-url $BNB_MAINNET_RPC \
  --private-key $PRIVATE_KEY
```

3. **Transfer Ownership** (if needed):
```bash
cast send <USD402_ADDRESS> "transferOwnership(address)" <NEW_OWNER> \
  --rpc-url $BNB_MAINNET_RPC \
  --private-key $PRIVATE_KEY
```

## Verification

If verification fails during deployment, you can verify manually:

```bash
forge verify-contract \
  --chain-id 56 \
  --num-of-optimizations 200 \
  --compiler-version v0.8.20 \
  --via-ir \
  <CONTRACT_ADDRESS> \
  src/USD402.sol:USD402 \
  --etherscan-api-key $BSCSCAN_API_KEY
```

## Security Notes

- Never commit your `.env` file with private keys
- Use a hardware wallet for mainnet deployments
- Verify the contract on BscScan after deployment
- Test thoroughly on testnet before mainnet deployment
- Consider using a multisig for the owner address

## Support

For issues or questions, contact the x402bscan team.
