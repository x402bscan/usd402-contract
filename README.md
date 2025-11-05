# USD402 - X402 Wrapped USD

**A secure ERC20 wrapper token for USDC, USDT, and USD1 on BNB Chain with EIP-3009 meta-transaction support.**

[![License: BUSL-1.1](https://img.shields.io/badge/License-BUSL--1.1-blue.svg)](https://github.com/x402bscan/usd402-contract/blob/main/LICENSE)
[![Solidity](https://img.shields.io/badge/Solidity-^0.8.20-blue)](https://soliditylang.org/)
[![Foundry](https://img.shields.io/badge/Built%20with-Foundry-orange)](https://getfoundry.sh/)

## 🎯 Overview

USD402 is a wrapped stablecoin that normalizes USDC, USDT, and USD1 (all 18 decimals on BSC) into a single 18-decimal ERC20 token on BNB Chain. It supports gasless transfers via EIP-3009 (transferWithAuthorization).

**Deployed Contract:** [`0x602620956eA9a67D72914d4f122733849Fbcc8Fd`](https://bscscan.com/address/0x602620956ea9a67d72914d4f122733849fbcc8fd)

## ✨ Features

- ✅ **Multi-token Support:** Wrap USDC, USDT, and USD1 into a single USD402 token
- ✅ **Unified Standard:** All stablecoins on BSC use 18 decimals (no conversion needed)
- ✅ **EIP-3009 Support:** Gasless transfers with `transferWithAuthorization` and `receiveWithAuthorization`
- ✅ **Security First:** Uses OpenZeppelin v5, ReentrancyGuard, and SafeERC20
- ✅ **Fee System:** Optional configurable fees (max 10%) for meta-transactions
- ✅ **CREATE2 Deployment:** Deterministic contract addresses across chains with parameterized tokens
- ✅ **Cross-Chain Compatible:** Same contract address on all EVM chains with same salt and owner

## 📋 Supported Tokens

| Token | Address | Decimals | Wrapped |
|-------|---------|----------|---------|
| USDC | `0x8AC76a51cc950d9822D68b83fE1Ad97B32Cd580d` | 18 | 18 |
| USDT | `0x55d398326f99059fF775485246999027B3197955` | 18 | 18 |
| USD1 | `0x8d0D000Ee44948FC98c9B98A4FA4921476f08B0d` | 18 | 18 |

## 🚀 Quick Start

### Prerequisites

- [Foundry](https://book.getfoundry.sh/getting-started/installation)
- BNB Chain RPC endpoint
- Private key with BNB for deployment

### Installation

```bash
git clone https://github.com/x402bscan/usd402-contract
cd usd402-contract
forge install
```

### Build

```bash
forge build
```

### Test

```bash
forge test
```

Run with gas report:
```bash
forge test --gas-report
```

## 📖 Usage

### Depositing Tokens

Wrap your stablecoins into USD402:

```solidity
// Approve USD402 contract to spend your USDC
IERC20(USDC).approve(address(usd402), amount);

// Deposit USDC and receive USD402
usd402.deposit(USDC, amount);
```

### Withdrawing Tokens

Unwrap USD402 back to the underlying token:

```solidity
// Withdraw USD402 back to USDC
usd402.withdraw(USDC, wrappedAmount);
```

### EIP-3009: Gasless Transfers

#### Transfer With Authorization

Send tokens with a signed authorization (gasless for the sender):

```javascript
const domain = {
    name: "X402 Wrapped USD",
    version: "1",
    chainId: 56,
    verifyingContract: "0x602620956eA9a67D72914d4f122733849Fbcc8Fd"
};

const types = {
    TransferWithAuthorization: [
        { name: "from", type: "address" },
        { name: "to", type: "address" },
        { name: "value", type: "uint256" },
        { name: "validAfter", type: "uint256" },
        { name: "validBefore", type: "uint256" },
        { name: "nonce", type: "bytes32" }
    ]
};

const message = {
    from: signerAddress,
    to: recipientAddress,
    value: amount,
    validAfter: 0,
    validBefore: Math.floor(Date.now() / 1000) + 3600,
    nonce: ethers.utils.randomBytes(32)
};

const signature = await signer._signTypedData(domain, types, message);

// Anyone can submit this transaction
await usd402.transferWithAuthorization(
    message.from,
    message.to,
    message.value,
    message.validAfter,
    message.validBefore,
    message.nonce,
    signature
);
```

#### Receive With Authorization

Request tokens from another address with their signed authorization (gasless for the receiver):

```javascript
const types = {
    ReceiveWithAuthorization: [
        { name: "from", type: "address" },
        { name: "to", type: "address" },
        { name: "value", type: "uint256" },
        { name: "validAfter", type: "uint256" },
        { name: "validBefore", type: "uint256" },
        { name: "nonce", type: "bytes32" }
    ]
};

const message = {
    from: payerAddress,
    to: receiverAddress,
    value: amount,
    validAfter: 0,
    validBefore: Math.floor(Date.now() / 1000) + 3600,
    nonce: ethers.utils.randomBytes(32)
};

const signature = await payer._signTypedData(domain, types, message);

// Receiver can pull tokens by submitting this transaction
await usd402.receiveWithAuthorization(
    message.from,
    message.to,
    message.value,
    message.validAfter,
    message.validBefore,
    message.nonce,
    signature
);
```

### Fee System

The contract supports optional fees on meta-transactions (max 10%):

```solidity
// Set treasury address (only owner)
usd402.setTreasury(treasuryAddress);

// Set fee for transferWithAuthorization (only owner)
usd402.setTransferFee(100); // 1% (100 basis points)

// Set fee for receiveWithAuthorization (only owner)
usd402.setReceiveFee(50); // 0.5% (50 basis points)

// Maximum fee is capped at 10% (1000 BPS)
```

### Admin Functions

```solidity
// Recover accidentally sent ERC20 tokens (only owner)
// Cannot recover supported stablecoins (USDC, USDT, USD1)
usd402.recoverToken(tokenAddress, recipientAddress, amount);
```

## 🔧 Development

### Run Local Node

```bash
anvil
```

### Deploy

1. Copy environment variables:
```bash
cp .env.example .env
```

2. Edit `.env` with your private key and RPC URL

3. Deploy to BNB Chain:
```bash
forge script script/Deploy.s.sol:DeployScript --rpc-url $BNB_MAINNET_RPC --broadcast --verify
```

**Note:** The deployment uses CREATE2 with parameterized token addresses. With the same `SALT` and owner address, the contract will have the same address on all EVM chains, even if the underlying stablecoin addresses differ.

### Verify Contract

```bash
forge verify-contract <CONTRACT_ADDRESS> src/USD402.sol:USD402 \
  --chain-id 56 \
  --constructor-args $(cast abi-encode "constructor(address)" <OWNER_ADDRESS>) \
  --etherscan-api-key $BSCSCAN_API_KEY
```

## 🔐 Security

### Security Features

- **ReentrancyGuard:** Protects against reentrancy attacks on deposit/withdraw
- **SafeERC20:** Safe token transfers with proper error handling
- **Access Control:** Ownable pattern for admin functions
- **EIP-712:** Typed structured data hashing for secure signatures
- **Nonce Management:** Prevents replay attacks on meta-transactions
- **Fee Limits:** Maximum fee capped at 10% (1000 basis points) to protect users
- **Token Recovery Protection:** Cannot recover supported stablecoins to protect user deposits

## 📊 Contract Info

**Network:** BNB Chain (BSC) Mainnet
**Contract:** [`0x602620956eA9a67D72914d4f122733849Fbcc8Fd`](https://bscscan.com/address/0x602620956ea9a67d72914d4f122733849fbcc8fd)
**Name:** X402 Wrapped USD
**Symbol:** USD402
**Decimals:** 18
**Domain Separator:** `0x62560b12cb5da3bd597827684057494337b3384e8e5e2b786f2fae97b680aff8`

## 🧪 Testing

The contract has 38 comprehensive tests covering:

- ✅ Deposit/Withdraw functionality
- ✅ EIP-3009 meta-transactions
- ✅ Fee calculations
- ✅ Precision handling (6 ↔ 18 decimals)
- ✅ Access control
- ✅ Edge cases and error conditions

Run tests:
```bash
forge test -vvv
```

Coverage report:
```bash
forge coverage
```

## 📝 License

This project is licensed under the Business Source License 1.1 (BUSL-1.1) - see the [LICENSE](LICENSE) file for details.

## 🔗 Links

- [BscScan](https://bscscan.com/address/0x7e646d9b7f532cc2655ed42ee081772ad27eb3d2)
- [Foundry Documentation](https://book.getfoundry.sh/)
- [EIP-3009 Specification](https://eips.ethereum.org/EIPS/eip-3009)
- [OpenZeppelin Contracts](https://docs.openzeppelin.com/contracts/)

## 👥 Contributing

Contributions are welcome! Please open an issue or submit a pull request.

## ⚠️ Disclaimer

This software is provided "as is", without warranty of any kind. Use at your own risk.

---

**Built with ❤️ by X402bscan Team**
