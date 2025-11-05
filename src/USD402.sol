// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {EIP712} from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title USD402
 * @notice X402bscan USD wrapped token
 * @dev ERC20 wrapper token with EIP-3009 (transferWithAuthorization) support
 * @dev Wraps USDC, USDT, and USD1 tokens on BNB Chain with meta-transaction capabilities
 * @dev Created by x402bscan team
 */
contract USD402 is ERC20, EIP712, Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    // EIP-3009 TypeHash
    // keccak256("TransferWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)")
    bytes32 public constant TRANSFER_WITH_AUTHORIZATION_TYPEHASH =
        0x7c7c6cdb67a18743f49ec6fa9b35f50d52ed05cbed4cc592e13b44501c1a2267;

    // keccak256("ReceiveWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)")
    bytes32 public constant RECEIVE_WITH_AUTHORIZATION_TYPEHASH =
        0xd099cc98ef71107a616c4f0f941f04c322d8e254fe26b3c6668db87aae413de8;

    // keccak256("CancelAuthorization(address authorizer,bytes32 nonce)")
    bytes32 public constant CANCEL_AUTHORIZATION_TYPEHASH =
        0x158b0a9edf7a828aad02f63cd515c68ef2f50ba807396f6d12842833a1597429;

    // Supported underlying tokens
    mapping(address => bool) public supportedTokens;

    // Token decimals mapping
    mapping(address => uint8) public tokenDecimals;

    // Track total deposits per underlying token (in underlying token decimals)
    mapping(address => uint256) public totalDeposits;

    // EIP-3009: authorizer => nonce => bool (true if used)
    mapping(address => mapping(bytes32 => bool)) private _authorizationStates;

    // Fee system
    address public treasury;
    uint256 public constant MAX_FEE_BPS = 1000; // Maximum fee: 10% (1000 BPS)
    uint256 public transferFeeBps; // Fee in basis points for transferWithAuthorization (1 BPS = 0.01%, max 1000 = 10%)
    uint256 public receiveFeeBps; // Fee in basis points for receiveWithAuthorization (1 BPS = 0.01%, max 1000 = 10%)

    // Events
    event Deposit(address indexed user, address indexed token, uint256 amount, uint256 wrapped);
    event Withdraw(address indexed user, address indexed token, uint256 amount, uint256 unwrapped);
    event AuthorizationUsed(address indexed authorizer, bytes32 indexed nonce);
    event AuthorizationCanceled(address indexed authorizer, bytes32 indexed nonce);
    event TreasuryUpdated(address indexed oldTreasury, address indexed newTreasury);
    event TransferFeeUpdated(uint256 oldFeeBps, uint256 newFeeBps);
    event ReceiveFeeUpdated(uint256 oldFeeBps, uint256 newFeeBps);
    event FeeCollected(address indexed from, address indexed treasury, uint256 feeAmount);
    event TokenRecovered(address indexed token, address indexed to, uint256 amount);

    /**
     * @notice Constructor
     * @param initialOwner The address that will own the contract
     * @param tokens Array of token addresses to support [USDC, USDT, USD1]
     * @param decimals Array of token decimals [6, 6, 18]
     */
    constructor(
        address initialOwner,
        address[3] memory tokens,
        uint8[3] memory decimals
    )
        ERC20("X402 Wrapped USD", "USD402")
        EIP712("X402 Wrapped USD", "1")
        Ownable(initialOwner)
    {
        require(tokens[0] != address(0), "USD402: token 0 cannot be zero address");
        require(tokens[1] != address(0), "USD402: token 1 cannot be zero address");
        require(tokens[2] != address(0), "USD402: token 2 cannot be zero address");
        require(decimals[0] == 6 || decimals[0] == 18, "USD402: invalid decimals for token 0");
        require(decimals[1] == 6 || decimals[1] == 18, "USD402: invalid decimals for token 1");
        require(decimals[2] == 6 || decimals[2] == 18, "USD402: invalid decimals for token 2");

        // Add supported tokens with their decimals
        for (uint256 i = 0; i < 3; i++) {
            supportedTokens[tokens[i]] = true;
            tokenDecimals[tokens[i]] = decimals[i];
        }

        // Initialize fee system
        treasury = initialOwner; // Default treasury is the initial owner
        transferFeeBps = 0; // No fee by default
        receiveFeeBps = 0; // No fee by default
    }

    /**
     * @notice Deposit underlying token and mint wrapped tokens
     * @param token Address of the underlying token (USDC, USDT, or USD1)
     * @param amount Amount of underlying tokens to deposit (in underlying token decimals)
     */
    function deposit(address token, uint256 amount) external nonReentrant {
        require(supportedTokens[token], "USD402: token not supported");
        require(amount > 0, "USD402: amount must be greater than 0");

        // Transfer underlying token from user
        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);

        // Calculate wrapped amount normalized to 18 decimals
        uint256 wrappedAmount = _normalizeAmount(token, amount);

        // Update accounting (store in original decimals)
        totalDeposits[token] += amount;

        // Mint wrapped tokens (18 decimals)
        _mint(msg.sender, wrappedAmount);

        emit Deposit(msg.sender, token, amount, wrappedAmount);
    }

    /**
     * @notice Withdraw underlying token by burning wrapped tokens
     * @param token Address of the underlying token to withdraw
     * @param wrappedAmount Amount of wrapped tokens (18 decimals) to burn
     */
    function withdraw(address token, uint256 wrappedAmount) external nonReentrant {
        require(supportedTokens[token], "USD402: token not supported");
        require(wrappedAmount > 0, "USD402: amount must be greater than 0");

        // Calculate underlying amount (denormalize from 18 decimals to token decimals)
        uint256 underlyingAmount = _denormalizeAmount(token, wrappedAmount);

        // Check that contract has enough underlying tokens
        require(totalDeposits[token] >= underlyingAmount, "USD402: insufficient liquidity");

        // Update accounting (in original decimals)
        totalDeposits[token] -= underlyingAmount;

        // Burn wrapped tokens (18 decimals)
        _burn(msg.sender, wrappedAmount);

        // Transfer underlying token to user
        IERC20(token).safeTransfer(msg.sender, underlyingAmount);

        emit Withdraw(msg.sender, token, underlyingAmount, wrappedAmount);
    }

    // ============ EIP-3009 Implementation ============

    /**
     * @notice Returns the state of an authorization
     * @param authorizer Authorizer's address
     * @param nonce Nonce of the authorization
     * @return True if the nonce is used
     */
    function authorizationState(address authorizer, bytes32 nonce)
        external
        view
        returns (bool)
    {
        return _authorizationStates[authorizer][nonce];
    }

    /**
     * @notice Execute a transfer with a signed authorization
     * @param from Payer's address (Authorizer)
     * @param to Payee's address
     * @param value Amount to be transferred
     * @param validAfter The time after which this is valid (unix time)
     * @param validBefore The time before which this is valid (unix time)
     * @param nonce Unique nonce
     * @param v v of the signature
     * @param r r of the signature
     * @param s s of the signature
     */
    function transferWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external {
        _transferWithAuthorization(
            from, to, value, validAfter, validBefore, nonce,
            abi.encodePacked(r, s, v)
        );
    }

    /**
     * @notice Execute a transfer with a signed authorization (signature bytes version)
     * @param from Payer's address (Authorizer)
     * @param to Payee's address
     * @param value Amount to be transferred
     * @param validAfter The time after which this is valid (unix time)
     * @param validBefore The time before which this is valid (unix time)
     * @param nonce Unique nonce
     * @param signature Signature byte array
     */
    function transferWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        bytes memory signature
    ) external {
        _transferWithAuthorization(
            from, to, value, validAfter, validBefore, nonce, signature
        );
    }

    /**
     * @notice Receive a transfer with a signed authorization from the payer
     * @dev This has an additional check to ensure that the payee's address matches msg.sender
     * @param from Payer's address (Authorizer)
     * @param to Payee's address
     * @param value Amount to be transferred
     * @param validAfter The time after which this is valid (unix time)
     * @param validBefore The time before which this is valid (unix time)
     * @param nonce Unique nonce
     * @param v v of the signature
     * @param r r of the signature
     * @param s s of the signature
     */
    function receiveWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external {
        _receiveWithAuthorization(
            from, to, value, validAfter, validBefore, nonce,
            abi.encodePacked(r, s, v)
        );
    }

    /**
     * @notice Receive a transfer with a signed authorization from the payer (signature bytes version)
     * @param from Payer's address (Authorizer)
     * @param to Payee's address
     * @param value Amount to be transferred
     * @param validAfter The time after which this is valid (unix time)
     * @param validBefore The time before which this is valid (unix time)
     * @param nonce Unique nonce
     * @param signature Signature byte array
     */
    function receiveWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        bytes memory signature
    ) external {
        _receiveWithAuthorization(
            from, to, value, validAfter, validBefore, nonce, signature
        );
    }

    /**
     * @notice Attempt to cancel an authorization
     * @param authorizer Authorizer's address
     * @param nonce Nonce of the authorization
     * @param v v of the signature
     * @param r r of the signature
     * @param s s of the signature
     */
    function cancelAuthorization(
        address authorizer,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external {
        _cancelAuthorization(authorizer, nonce, abi.encodePacked(r, s, v));
    }

    /**
     * @notice Attempt to cancel an authorization (signature bytes version)
     * @param authorizer Authorizer's address
     * @param nonce Nonce of the authorization
     * @param signature Signature byte array
     */
    function cancelAuthorization(
        address authorizer,
        bytes32 nonce,
        bytes memory signature
    ) external {
        _cancelAuthorization(authorizer, nonce, signature);
    }

    // ============ Internal Functions ============

    /**
     * @dev Normalize amount from token decimals to 18 decimals
     * @param token Address of the underlying token
     * @param amount Amount in token's native decimals
     * @return Normalized amount in 18 decimals
     */
    function _normalizeAmount(address token, uint256 amount) internal view returns (uint256) {
        uint8 decimals = tokenDecimals[token];
        if (decimals == 18) {
            return amount;
        }
        // Scale up from 6 decimals to 18 decimals (multiply by 10^12)
        return amount * (10 ** (18 - decimals));
    }

    /**
     * @dev Denormalize amount from 18 decimals to token decimals
     * @param token Address of the underlying token
     * @param amount Amount in 18 decimals
     * @return Denormalized amount in token's native decimals
     */
    function _denormalizeAmount(address token, uint256 amount) internal view returns (uint256) {
        uint8 decimals = tokenDecimals[token];
        if (decimals == 18) {
            return amount;
        }
        // Scale down from 18 decimals to 6 decimals (divide by 10^12)
        uint256 scaleFactor = 10 ** (18 - decimals);

        // Check for precision loss: amount must be divisible by scaleFactor
        require(amount % scaleFactor == 0, "USD402: precision loss in conversion");

        return amount / scaleFactor;
    }

    /**
     * @dev Internal implementation of transferWithAuthorization
     */
    function _transferWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        bytes memory signature
    ) internal {
        _requireValidAuthorization(from, nonce, validAfter, validBefore);

        bytes32 structHash = keccak256(
            abi.encode(
                TRANSFER_WITH_AUTHORIZATION_TYPEHASH,
                from,
                to,
                value,
                validAfter,
                validBefore,
                nonce
            )
        );

        _requireValidSignature(from, structHash, signature);
        _markAuthorizationAsUsed(from, nonce);

        // Calculate and collect fee if applicable
        uint256 fee = 0;
        uint256 amountAfterFee = value;

        if (transferFeeBps > 0 && treasury != address(0)) {
            // Calculate fee with round down (standard practice)
            fee = (value * transferFeeBps) / 10000;

            // Ensure we don't lose precision in the total
            // amountAfterFee + fee should equal value
            amountAfterFee = value - fee;

            if (fee > 0) {
                _transfer(from, treasury, fee);
                emit FeeCollected(from, treasury, fee);
            }
        }

        // Transfer the remaining amount to recipient
        if (amountAfterFee > 0) {
            _transfer(from, to, amountAfterFee);
        }
    }

    /**
     * @dev Internal implementation of receiveWithAuthorization
     */
    function _receiveWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        bytes memory signature
    ) internal {
        require(to == msg.sender, "USD402: caller must be the payee");
        _requireValidAuthorization(from, nonce, validAfter, validBefore);

        bytes32 structHash = keccak256(
            abi.encode(
                RECEIVE_WITH_AUTHORIZATION_TYPEHASH,
                from,
                to,
                value,
                validAfter,
                validBefore,
                nonce
            )
        );

        _requireValidSignature(from, structHash, signature);
        _markAuthorizationAsUsed(from, nonce);

        // Calculate and collect fee if applicable
        uint256 fee = 0;
        uint256 amountAfterFee = value;

        if (receiveFeeBps > 0 && treasury != address(0)) {
            // Calculate fee with round down (standard practice)
            fee = (value * receiveFeeBps) / 10000;

            // Ensure we don't lose precision in the total
            // amountAfterFee + fee should equal value
            amountAfterFee = value - fee;

            if (fee > 0) {
                _transfer(from, treasury, fee);
                emit FeeCollected(from, treasury, fee);
            }
        }

        // Transfer the remaining amount to recipient
        if (amountAfterFee > 0) {
            _transfer(from, to, amountAfterFee);
        }
    }

    /**
     * @dev Internal implementation of cancelAuthorization
     */
    function _cancelAuthorization(
        address authorizer,
        bytes32 nonce,
        bytes memory signature
    ) internal {
        _requireUnusedAuthorization(authorizer, nonce);

        bytes32 structHash = keccak256(
            abi.encode(CANCEL_AUTHORIZATION_TYPEHASH, authorizer, nonce)
        );

        _requireValidSignature(authorizer, structHash, signature);
        _authorizationStates[authorizer][nonce] = true;
        emit AuthorizationCanceled(authorizer, nonce);
    }

    /**
     * @dev Validates signature
     */
    function _requireValidSignature(
        address signer,
        bytes32 structHash,
        bytes memory signature
    ) private view {
        bytes32 digest = _hashTypedDataV4(structHash);
        address recoveredSigner = ECDSA.recover(digest, signature);
        require(recoveredSigner == signer, "USD402: invalid signature");
    }

    /**
     * @dev Check that an authorization is unused
     */
    function _requireUnusedAuthorization(address authorizer, bytes32 nonce)
        private
        view
    {
        require(
            !_authorizationStates[authorizer][nonce],
            "USD402: authorization is used or canceled"
        );
    }

    /**
     * @dev Check that authorization is valid
     */
    function _requireValidAuthorization(
        address authorizer,
        bytes32 nonce,
        uint256 validAfter,
        uint256 validBefore
    ) private view {
        require(
            block.timestamp > validAfter,
            "USD402: authorization is not yet valid"
        );
        require(
            block.timestamp < validBefore,
            "USD402: authorization is expired"
        );
        _requireUnusedAuthorization(authorizer, nonce);
    }

    /**
     * @dev Mark an authorization as used
     */
    function _markAuthorizationAsUsed(address authorizer, bytes32 nonce)
        private
    {
        _authorizationStates[authorizer][nonce] = true;
        emit AuthorizationUsed(authorizer, nonce);
    }

    // ============ Admin Functions ============

    /**
     * @notice Set the treasury address
     * @param newTreasury New treasury address
     */
    function setTreasury(address newTreasury) external onlyOwner {
        require(newTreasury != address(0), "USD402: treasury cannot be zero address");
        address oldTreasury = treasury;
        treasury = newTreasury;
        emit TreasuryUpdated(oldTreasury, newTreasury);
    }

    /**
     * @notice Set the transfer fee in basis points for transferWithAuthorization
     * @param newFeeBps New fee in basis points (1 BPS = 0.01%, max 1000 = 10%)
     */
    function setTransferFee(uint256 newFeeBps) external onlyOwner {
        require(newFeeBps <= MAX_FEE_BPS, "USD402: fee cannot exceed 10%");
        uint256 oldFeeBps = transferFeeBps;
        transferFeeBps = newFeeBps;
        emit TransferFeeUpdated(oldFeeBps, newFeeBps);
    }

    /**
     * @notice Set the receive fee in basis points for receiveWithAuthorization
     * @param newFeeBps New fee in basis points (1 BPS = 0.01%, max 1000 = 10%)
     */
    function setReceiveFee(uint256 newFeeBps) external onlyOwner {
        require(newFeeBps <= MAX_FEE_BPS, "USD402: fee cannot exceed 10%");
        uint256 oldFeeBps = receiveFeeBps;
        receiveFeeBps = newFeeBps;
        emit ReceiveFeeUpdated(oldFeeBps, newFeeBps);
    }

    /**
     * @notice Recover ERC20 tokens accidentally sent to this contract
     * @dev Cannot recover supported stablecoins (USDC, USDT, USD1) to protect user deposits
     * @param token Address of the token to recover
     * @param to Address to send the recovered tokens to
     * @param amount Amount of tokens to recover
     */
    function recoverToken(address token, address to, uint256 amount) external onlyOwner nonReentrant {
        require(token != address(0), "USD402: token cannot be zero address");
        require(to != address(0), "USD402: recipient cannot be zero address");
        require(!supportedTokens[token], "USD402: cannot recover supported tokens");
        require(amount > 0, "USD402: amount must be greater than 0");

        IERC20(token).safeTransfer(to, amount);
        emit TokenRecovered(token, to, amount);
    }

    // ============ View Functions ============

    /**
     * @notice Check if a token is supported
     * @param token Address of the token to check
     * @return True if the token is supported
     */
    function isTokenSupported(address token) external view returns (bool) {
        return supportedTokens[token];
    }

    /**
     * @notice Get the decimals of a supported token
     * @param token Address of the token
     * @return Number of decimals
     */
    function getTokenDecimals(address token) external view returns (uint8) {
        require(supportedTokens[token], "USD402: token not supported");
        return tokenDecimals[token];
    }

    /**
     * @notice Calculate the fee for a given transfer amount
     * @param amount The transfer amount
     * @return The fee amount
     */
    function calculateFee(uint256 amount) external view returns (uint256) {
        if (transferFeeBps == 0) {
            return 0;
        }
        return (amount * transferFeeBps) / 10000;
    }

    /**
     * @notice Get the EIP-712 domain separator
     * @dev This is exposed for easier integration with clients, SDKs, and subgraphs
     * @return The domain separator hash
     */
    function DOMAIN_SEPARATOR() external view returns (bytes32) {
        return _domainSeparatorV4();
    }

    // ============ ETH Protection ============

    /**
     * @notice Reject ETH transfers to this contract
     * @dev This contract is designed to work only with ERC20 stablecoins
     */
    receive() external payable {
        revert("USD402: contract does not accept ETH");
    }

    /**
     * @notice Reject ETH transfers and invalid function calls
     * @dev This contract is designed to work only with ERC20 stablecoins
     */
    fallback() external payable {
        revert("USD402: contract does not accept ETH or invalid calls");
    }
}
