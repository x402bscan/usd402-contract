// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {USD402Testable} from "./USD402Testable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract MockERC20 is IERC20 {
    string public name;
    string public symbol;
    uint8 public decimals;
    uint256 public totalSupply;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    constructor(string memory _name, string memory _symbol, uint8 _decimals) {
        name = _name;
        symbol = _symbol;
        decimals = _decimals;
    }

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
        totalSupply += amount;
        emit Transfer(address(0), to, amount);
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        emit Transfer(msg.sender, to, amount);
        return true;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        allowance[from][msg.sender] -= amount;
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
        return true;
    }
}

contract USD402Test is Test {
    USD402Testable public usd402;
    MockERC20 public mockUSDC;
    MockERC20 public mockUSDT;
    MockERC20 public mockUSD1;

    address public owner;
    address public user1;
    address public user2;

    uint256 constant USDC_AMOUNT = 1000 * 1e6; // 1000 USDC (6 decimals)
    uint256 constant USDT_AMOUNT = 500 * 1e6;  // 500 USDT (6 decimals)
    uint256 constant USD1_AMOUNT = 2000 * 1e18; // 2000 USD1 (18 decimals)

    event Deposit(address indexed user, address indexed token, uint256 amount, uint256 wrapped);
    event Withdraw(address indexed user, address indexed token, uint256 amount, uint256 unwrapped);
    event AuthorizationUsed(address indexed authorizer, bytes32 indexed nonce);
    event TreasuryUpdated(address indexed oldTreasury, address indexed newTreasury);
    event TransferFeeUpdated(uint256 oldFeeBps, uint256 newFeeBps);
    event ReceiveFeeUpdated(uint256 oldFeeBps, uint256 newFeeBps);
    event FeeCollected(address indexed from, address indexed treasury, uint256 feeAmount);
    event TokenRecovered(address indexed token, address indexed to, uint256 amount);

    function setUp() public {
        owner = address(this);
        user1 = makeAddr("user1");
        user2 = makeAddr("user2");

        // Deploy mock tokens
        mockUSDC = new MockERC20("Mock USDC", "USDC", 6);
        mockUSDT = new MockERC20("Mock USDT", "USDT", 6);
        mockUSD1 = new MockERC20("Mock USD1", "USD1", 18);

        // Deploy USD402Testable with token addresses
        address[3] memory tokens = [
            address(mockUSDC),
            address(mockUSDT),
            address(mockUSD1)
        ];
        uint8[3] memory decimals = [uint8(6), uint8(6), uint8(18)];
        usd402 = new USD402Testable(owner, tokens, decimals);

        // Mint tokens to users
        mockUSDC.mint(user1, USDC_AMOUNT * 10);
        mockUSDT.mint(user1, USDT_AMOUNT * 10);
        mockUSD1.mint(user1, USD1_AMOUNT * 10);

        mockUSDC.mint(user2, USDC_AMOUNT * 10);
        mockUSDT.mint(user2, USDT_AMOUNT * 10);
        mockUSD1.mint(user2, USD1_AMOUNT * 10);
    }

    function testInitialState() public view {
        assertEq(usd402.name(), "X402 Wrapped USD");
        assertEq(usd402.symbol(), "USD402");
        assertEq(usd402.decimals(), 18);
        assertEq(usd402.totalSupply(), 0);
    }

    function testSupportedTokens() public view {
        // Tokens should be supported from constructor
        assertTrue(usd402.supportedTokens(address(mockUSDC)));
        assertTrue(usd402.supportedTokens(address(mockUSDT)));
        assertTrue(usd402.supportedTokens(address(mockUSD1)));
    }

    function testDepositUSDC() public {
        // Add mock USDC as supported

        uint256 depositAmount = 1000 * 1e6; // 1000 USDC
        uint256 expectedWrapped = 1000 * 1e18; // 1000 USD402 (normalized to 18 decimals)

        vm.startPrank(user1);
        mockUSDC.approve(address(usd402), depositAmount);

        vm.expectEmit(true, true, false, true);
        emit Deposit(user1, address(mockUSDC), depositAmount, expectedWrapped);

        usd402.deposit(address(mockUSDC), depositAmount);
        vm.stopPrank();

        assertEq(usd402.balanceOf(user1), expectedWrapped);
        assertEq(usd402.totalSupply(), expectedWrapped);
        assertEq(usd402.totalDeposits(address(mockUSDC)), depositAmount);
        assertEq(mockUSDC.balanceOf(address(usd402)), depositAmount);
    }

    function testDepositUSD1() public {
        // Add mock USD1 as supported

        uint256 depositAmount = 2000 * 1e18; // 2000 USD1
        uint256 expectedWrapped = 2000 * 1e18; // 2000 USD402 (same, both 18 decimals)

        vm.startPrank(user1);
        mockUSD1.approve(address(usd402), depositAmount);

        vm.expectEmit(true, true, false, true);
        emit Deposit(user1, address(mockUSD1), depositAmount, expectedWrapped);

        usd402.deposit(address(mockUSD1), depositAmount);
        vm.stopPrank();

        assertEq(usd402.balanceOf(user1), expectedWrapped);
        assertEq(usd402.totalSupply(), expectedWrapped);
    }

    function testWithdrawUSDC() public {
        // Setup: deposit first
        testDepositUSDC();

        uint256 withdrawWrapped = 500 * 1e18; // 500 USD402
        uint256 expectedUnderlying = 500 * 1e6; // 500 USDC

        vm.startPrank(user1);

        uint256 balanceBefore = mockUSDC.balanceOf(user1);

        vm.expectEmit(true, true, false, true);
        emit Withdraw(user1, address(mockUSDC), expectedUnderlying, withdrawWrapped);

        usd402.withdraw(address(mockUSDC), withdrawWrapped);
        vm.stopPrank();

        assertEq(usd402.balanceOf(user1), 500 * 1e18); // 500 USD402 remaining
        assertEq(mockUSDC.balanceOf(user1), balanceBefore + expectedUnderlying);
        assertEq(usd402.totalDeposits(address(mockUSDC)), 500 * 1e6);
    }

    function testCannotDepositUnsupportedToken() public {
        MockERC20 unsupportedToken = new MockERC20("Unsupported", "UNS", 18);
        unsupportedToken.mint(user1, 1000 * 1e18);

        vm.startPrank(user1);
        unsupportedToken.approve(address(usd402), 1000 * 1e18);

        vm.expectRevert("USD402: token not supported");
        usd402.deposit(address(unsupportedToken), 1000 * 1e18);
        vm.stopPrank();
    }

    function testCannotWithdrawMoreThanDeposited() public {
        testDepositUSDC();

        vm.startPrank(user1);
        vm.expectRevert("USD402: insufficient liquidity");
        usd402.withdraw(address(mockUSDC), 2000 * 1e18); // Trying to withdraw more than deposited
        vm.stopPrank();
    }

    function testTransferWrappedTokens() public {
        testDepositUSDC();

        uint256 transferAmount = 100 * 1e18;

        vm.startPrank(user1);
        usd402.transfer(user2, transferAmount);
        vm.stopPrank();

        assertEq(usd402.balanceOf(user1), 900 * 1e18);
        assertEq(usd402.balanceOf(user2), 100 * 1e18);
    }

    function testTransferAndWithdraw() public {
        // This test verifies the critical fix: users can withdraw after receiving tokens via transfer

        uint256 depositAmount = 1000 * 1e6; // 1000 USDC
        uint256 wrappedAmount = 1000 * 1e18; // 1000 USD402

        // User1 deposits USDC
        vm.startPrank(user1);
        mockUSDC.approve(address(usd402), depositAmount);
        usd402.deposit(address(mockUSDC), depositAmount);

        // User1 transfers all tokens to user2
        usd402.transfer(user2, wrappedAmount);
        vm.stopPrank();

        // User2 should be able to withdraw even though they didn't deposit
        vm.startPrank(user2);
        uint256 withdrawAmount = 500 * 1e18; // 500 USD402
        uint256 expectedUnderlying = 500 * 1e6; // 500 USDC

        usd402.withdraw(address(mockUSDC), withdrawAmount);

        assertEq(mockUSDC.balanceOf(user2), USDC_AMOUNT * 10 + expectedUnderlying);
        assertEq(usd402.balanceOf(user2), 500 * 1e18);
        vm.stopPrank();
    }

    function testEIP3009TransferWithAuthorization() public {
        // Setup authorization parameters
        address to = user2;
        uint256 value = 100 * 1e18;
        uint256 validAfter = 0;
        uint256 validBefore = block.timestamp + 1 hours;
        bytes32 nonce = keccak256("test-nonce");

        // Create private key for user1
        uint256 user1PrivateKey = 0x1234;
        address user1Signer = vm.addr(user1PrivateKey);

        // Add token and setup

        mockUSDC.mint(user1Signer, USDC_AMOUNT);

        vm.startPrank(user1Signer);
        mockUSDC.approve(address(usd402), USDC_AMOUNT);
        usd402.deposit(address(mockUSDC), USDC_AMOUNT);
        vm.stopPrank();

        // Build EIP-712 digest
        bytes32 structHash = keccak256(
            abi.encode(
                usd402.TRANSFER_WITH_AUTHORIZATION_TYPEHASH(),
                user1Signer,
                to,
                value,
                validAfter,
                validBefore,
                nonce
            )
        );

        // Get domain separator using eip712Domain()
        (
            ,
            string memory name,
            string memory version,
            uint256 chainId,
            address verifyingContract,
            ,
        ) = usd402.eip712Domain();

        bytes32 domainSeparator = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256(bytes(name)),
                keccak256(bytes(version)),
                chainId,
                verifyingContract
            )
        );
        bytes32 digest = keccak256(
            abi.encodePacked("\x19\x01", domainSeparator, structHash)
        );

        // Sign the digest
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(user1PrivateKey, digest);

        // Execute transferWithAuthorization
        vm.expectEmit(true, true, false, false);
        emit AuthorizationUsed(user1Signer, nonce);

        usd402.transferWithAuthorization(
            user1Signer,
            to,
            value,
            validAfter,
            validBefore,
            nonce,
            v,
            r,
            s
        );

        // Verify balances
        assertEq(usd402.balanceOf(user1Signer), 900 * 1e18);
        assertEq(usd402.balanceOf(to), 100 * 1e18);

        // Verify nonce is used
        assertTrue(usd402.authorizationState(user1Signer, nonce));
    }

    function testCannotReuseNonce() public {
        address to = user2;
        uint256 value = 100 * 1e18;
        uint256 validAfter = 0;
        uint256 validBefore = block.timestamp + 1 hours;
        bytes32 nonce = keccak256("test-nonce-reuse");

        uint256 user1PrivateKey = 0x5678;
        address user1Signer = vm.addr(user1PrivateKey);


        mockUSDC.mint(user1Signer, USDC_AMOUNT * 2);

        vm.startPrank(user1Signer);
        mockUSDC.approve(address(usd402), USDC_AMOUNT * 2);
        usd402.deposit(address(mockUSDC), USDC_AMOUNT * 2);
        vm.stopPrank();

        bytes32 structHash = keccak256(
            abi.encode(
                usd402.TRANSFER_WITH_AUTHORIZATION_TYPEHASH(),
                user1Signer,
                to,
                value,
                validAfter,
                validBefore,
                nonce
            )
        );

        (
            ,
            string memory name2,
            string memory version2,
            uint256 chainId2,
            address verifyingContract2,
            ,
        ) = usd402.eip712Domain();

        bytes32 domainSeparator2 = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256(bytes(name2)),
                keccak256(bytes(version2)),
                chainId2,
                verifyingContract2
            )
        );

        bytes32 digest = keccak256(
            abi.encodePacked("\x19\x01", domainSeparator2, structHash)
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(user1PrivateKey, digest);

        // First authorization should succeed
        usd402.transferWithAuthorization(
            user1Signer, to, value, validAfter, validBefore, nonce, v, r, s
        );

        // Second authorization with same nonce should fail
        vm.expectRevert("USD402: authorization is used or canceled");
        usd402.transferWithAuthorization(
            user1Signer, to, value, validAfter, validBefore, nonce, v, r, s
        );
    }

    function testGetTokenDecimals() public {

        assertEq(usd402.getTokenDecimals(address(mockUSDC)), 6);
        assertEq(usd402.getTokenDecimals(address(mockUSD1)), 18);
    }

    function testIsTokenSupported() public view {
        // Tokens should be supported from constructor
        assertTrue(usd402.isTokenSupported(address(mockUSDC)));
        assertTrue(usd402.isTokenSupported(address(mockUSDT)));
        assertTrue(usd402.isTokenSupported(address(mockUSD1)));
    }

    function testCannotWithdrawWithPrecisionLoss() public {

        uint256 depositAmount = 1000 * 1e6; // 1000 USDC

        vm.startPrank(user1);
        mockUSDC.approve(address(usd402), depositAmount);
        usd402.deposit(address(mockUSDC), depositAmount);

        // Try to withdraw an amount that would cause precision loss
        // 1000.000000000001 USD402 (18 decimals) cannot be converted to 6 decimals without loss
        uint256 invalidAmount = 1000 * 1e18 + 1; // Not divisible by 10^12

        vm.expectRevert("USD402: precision loss in conversion");
        usd402.withdraw(address(mockUSDC), invalidAmount);
        vm.stopPrank();
    }

    function testPrecisionPreservedInRoundTrip() public {

        uint256 depositAmount = 123456789; // 123.456789 USDC (6 decimals)
        uint256 expectedWrapped = 123456789 * 1e12; // Normalized to 18 decimals

        vm.startPrank(user1);
        mockUSDC.approve(address(usd402), depositAmount);
        usd402.deposit(address(mockUSDC), depositAmount);

        assertEq(usd402.balanceOf(user1), expectedWrapped);

        // Withdraw the exact amount - should work without precision loss
        usd402.withdraw(address(mockUSDC), expectedWrapped);

        assertEq(usd402.balanceOf(user1), 0);
        assertEq(mockUSDC.balanceOf(user1), USDC_AMOUNT * 10); // Back to original balance
        vm.stopPrank();
    }

    function testSetTreasury() public {
        address newTreasury = makeAddr("newTreasury");

        vm.expectEmit(true, true, false, false);
        emit TreasuryUpdated(owner, newTreasury);

        usd402.setTreasury(newTreasury);

        assertEq(usd402.treasury(), newTreasury);
    }

    function testCannotSetTreasuryToZeroAddress() public {
        vm.expectRevert("USD402: treasury cannot be zero address");
        usd402.setTreasury(address(0));
    }

    function testOnlyOwnerCanSetTreasury() public {
        address newTreasury = makeAddr("newTreasury");

        vm.prank(user1);
        vm.expectRevert();
        usd402.setTreasury(newTreasury);
    }

    function testSetTransferFee() public {
        uint256 newFee = 100; // 1%

        vm.expectEmit(true, true, false, false);
        emit TransferFeeUpdated(0, newFee);

        usd402.setTransferFee(newFee);

        assertEq(usd402.transferFeeBps(), newFee);
    }

    function testCannotSetFeeAbove10Percent() public {
        vm.expectRevert("USD402: fee cannot exceed 10%");
        usd402.setTransferFee(1001);
    }

    function testOnlyOwnerCanSetFee() public {
        vm.prank(user1);
        vm.expectRevert();
        usd402.setTransferFee(100);
    }

    function testCalculateFee() public {
        usd402.setTransferFee(100); // 1%

        uint256 amount = 1000 * 1e18;
        uint256 expectedFee = 10 * 1e18; // 1% of 1000

        assertEq(usd402.calculateFee(amount), expectedFee);
    }

    function testTransferWithAuthorizationWithFee() public {
        address treasury = makeAddr("treasury");
        usd402.setTreasury(treasury);
        usd402.setTransferFee(100); // 1%

        uint256 user1PrivateKey = 0xABCD;
        address user1Signer = vm.addr(user1PrivateKey);


        mockUSDC.mint(user1Signer, USDC_AMOUNT);

        vm.startPrank(user1Signer);
        mockUSDC.approve(address(usd402), USDC_AMOUNT);
        usd402.deposit(address(mockUSDC), USDC_AMOUNT);
        vm.stopPrank();

        uint256 value = 100 * 1e18;
        uint256 expectedFee = 1 * 1e18; // 1%
        uint256 expectedAmountToReceiver = 99 * 1e18;

        bytes32 nonce = keccak256("test-fee-nonce");
        uint256 validAfter = 0;
        uint256 validBefore = block.timestamp + 1 hours;

        bytes32 structHash = keccak256(
            abi.encode(
                usd402.TRANSFER_WITH_AUTHORIZATION_TYPEHASH(),
                user1Signer,
                user2,
                value,
                validAfter,
                validBefore,
                nonce
            )
        );

        (
            ,
            string memory name,
            string memory version,
            uint256 chainId,
            address verifyingContract,
            ,
        ) = usd402.eip712Domain();

        bytes32 domainSeparator = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256(bytes(name)),
                keccak256(bytes(version)),
                chainId,
                verifyingContract
            )
        );

        bytes32 digest = keccak256(
            abi.encodePacked("\x19\x01", domainSeparator, structHash)
        );

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(user1PrivateKey, digest);

        usd402.transferWithAuthorization(
            user1Signer, user2, value, validAfter, validBefore, nonce, v, r, s
        );

        assertEq(usd402.balanceOf(treasury), expectedFee);
        assertEq(usd402.balanceOf(user2), expectedAmountToReceiver);
        assertEq(usd402.balanceOf(user1Signer), 900 * 1e18);
    }

    function testFeeRoundingDoesNotLoseTokens() public {
        address treasury = makeAddr("treasury");
        usd402.setTreasury(treasury);
        usd402.setTransferFee(333); // 3.33% - will cause rounding

        uint256 user1PrivateKey = 0xDEAD;
        address user1Signer = vm.addr(user1PrivateKey);


        mockUSDC.mint(user1Signer, USDC_AMOUNT);

        vm.startPrank(user1Signer);
        mockUSDC.approve(address(usd402), USDC_AMOUNT);
        usd402.deposit(address(mockUSDC), USDC_AMOUNT);
        vm.stopPrank();

        uint256 value = 100 * 1e18;
        // 100 * 333 / 10000 = 3.33 -> rounds down to 3.33...
        uint256 expectedFee = (value * 333) / 10000; // Will round down
        uint256 expectedAmountToReceiver = value - expectedFee;

        // Verify no tokens are lost
        assertEq(expectedFee + expectedAmountToReceiver, value);

        bytes32 nonce = keccak256("test-rounding-nonce");
        uint256 validAfter = 0;
        uint256 validBefore = block.timestamp + 1 hours;

        bytes32 structHash = keccak256(
            abi.encode(
                usd402.TRANSFER_WITH_AUTHORIZATION_TYPEHASH(),
                user1Signer,
                user2,
                value,
                validAfter,
                validBefore,
                nonce
            )
        );

        (
            ,
            string memory name,
            string memory version,
            uint256 chainId,
            address verifyingContract,
            ,
        ) = usd402.eip712Domain();

        bytes32 domainSeparator = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256(bytes(name)),
                keccak256(bytes(version)),
                chainId,
                verifyingContract
            )
        );

        bytes32 digest = keccak256(
            abi.encodePacked("\x19\x01", domainSeparator, structHash)
        );

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(user1PrivateKey, digest);

        uint256 balanceBefore = usd402.balanceOf(user1Signer);

        usd402.transferWithAuthorization(
            user1Signer, user2, value, validAfter, validBefore, nonce, v, r, s
        );

        // Verify all tokens are accounted for (no loss)
        assertEq(
            usd402.balanceOf(user1Signer) + usd402.balanceOf(user2) + usd402.balanceOf(treasury),
            balanceBefore
        );
        assertEq(usd402.balanceOf(treasury), expectedFee);
        assertEq(usd402.balanceOf(user2), expectedAmountToReceiver);
    }

    function testCannotReceiveETH() public {
        vm.deal(user1, 10 ether);

        vm.startPrank(user1);
        (bool success,) = address(usd402).call{value: 1 ether}("");
        assertFalse(success, "ETH transfer should fail");
        vm.stopPrank();
    }

    function testFallbackRevertsOnETH() public {
        vm.deal(user1, 10 ether);

        vm.startPrank(user1);
        (bool success,) = address(usd402).call{value: 1 ether}(abi.encodeWithSignature("nonExistentFunction()"));
        assertFalse(success, "ETH transfer via fallback should fail");
        vm.stopPrank();
    }

    function testFallbackRevertsOnInvalidCall() public {
        vm.startPrank(user1);
        (bool success,) = address(usd402).call(abi.encodeWithSignature("nonExistentFunction()"));
        assertFalse(success, "Invalid call should fail");
        vm.stopPrank();
    }

    function testRecoverTokenSuccess() public {
        // Create a random token that is not supported
        MockERC20 randomToken = new MockERC20("Random Token", "RND", 18);
        uint256 recoverAmount = 1000 * 1e18;

        // Mint tokens to the USD402 contract (simulating accidental transfer)
        randomToken.mint(address(usd402), recoverAmount);

        assertEq(randomToken.balanceOf(address(usd402)), recoverAmount);
        assertEq(randomToken.balanceOf(user2), 0);

        // Owner recovers the tokens
        vm.expectEmit(true, true, false, true);
        emit TokenRecovered(address(randomToken), user2, recoverAmount);

        usd402.recoverToken(address(randomToken), user2, recoverAmount);

        assertEq(randomToken.balanceOf(address(usd402)), 0);
        assertEq(randomToken.balanceOf(user2), recoverAmount);
    }

    function testCannotRecoverSupportedTokens() public {

        // Mint some USDC to the contract
        mockUSDC.mint(address(usd402), USDC_AMOUNT);

        vm.expectRevert("USD402: cannot recover supported tokens");
        usd402.recoverToken(address(mockUSDC), user2, USDC_AMOUNT);
    }

    function testCannotRecoverZeroAddress() public {
        vm.expectRevert("USD402: token cannot be zero address");
        usd402.recoverToken(address(0), user2, 1000);
    }

    function testCannotRecoverToZeroAddress() public {
        MockERC20 randomToken = new MockERC20("Random Token", "RND", 18);

        vm.expectRevert("USD402: recipient cannot be zero address");
        usd402.recoverToken(address(randomToken), address(0), 1000);
    }

    function testCannotRecoverZeroAmount() public {
        MockERC20 randomToken = new MockERC20("Random Token", "RND", 18);

        vm.expectRevert("USD402: amount must be greater than 0");
        usd402.recoverToken(address(randomToken), user2, 0);
    }

    function testOnlyOwnerCanRecoverTokens() public {
        MockERC20 randomToken = new MockERC20("Random Token", "RND", 18);
        uint256 recoverAmount = 1000 * 1e18;

        randomToken.mint(address(usd402), recoverAmount);

        vm.prank(user1);
        vm.expectRevert();
        usd402.recoverToken(address(randomToken), user2, recoverAmount);
    }

    function testDomainSeparator() public view {
        // Verify DOMAIN_SEPARATOR is exposed and returns a valid hash
        bytes32 domainSeparator = usd402.DOMAIN_SEPARATOR();

        // Domain separator should not be zero
        assertTrue(domainSeparator != bytes32(0), "Domain separator should not be zero");

        // Verify it matches the manually constructed domain separator
        (
            ,
            string memory name,
            string memory version,
            uint256 chainId,
            address verifyingContract,
            ,
        ) = usd402.eip712Domain();

        bytes32 expectedDomainSeparator = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256(bytes(name)),
                keccak256(bytes(version)),
                chainId,
                verifyingContract
            )
        );

        assertEq(domainSeparator, expectedDomainSeparator, "Domain separator should match");
    }

    function testSetReceiveFee() public {
        uint256 newFee = 50; // 0.5%

        vm.expectEmit(true, true, false, false);
        emit ReceiveFeeUpdated(0, newFee);

        usd402.setReceiveFee(newFee);

        assertEq(usd402.receiveFeeBps(), newFee);
    }

    function testCannotSetReceiveFeeAbove10Percent() public {
        vm.expectRevert("USD402: fee cannot exceed 10%");
        usd402.setReceiveFee(1001);
    }

    function testOnlyOwnerCanSetReceiveFee() public {
        vm.prank(user1);
        vm.expectRevert();
        usd402.setReceiveFee(100);
    }

    function testReceiveWithAuthorizationWithFee() public {
        address treasury = makeAddr("treasury");
        usd402.setTreasury(treasury);
        usd402.setReceiveFee(100); // 1%

        uint256 user1PrivateKey = 0xFEED;
        address user1Signer = vm.addr(user1PrivateKey);


        mockUSDC.mint(user1Signer, USDC_AMOUNT);

        vm.startPrank(user1Signer);
        mockUSDC.approve(address(usd402), USDC_AMOUNT);
        usd402.deposit(address(mockUSDC), USDC_AMOUNT);
        vm.stopPrank();

        uint256 value = 100 * 1e18;
        uint256 expectedFee = 1 * 1e18; // 1%
        uint256 expectedAmountToReceiver = 99 * 1e18;

        bytes32 nonce = keccak256("test-receive-fee-nonce");
        uint256 validAfter = 0;
        uint256 validBefore = block.timestamp + 1 hours;

        bytes32 structHash = keccak256(
            abi.encode(
                usd402.RECEIVE_WITH_AUTHORIZATION_TYPEHASH(),
                user1Signer,
                user2,
                value,
                validAfter,
                validBefore,
                nonce
            )
        );

        (
            ,
            string memory name,
            string memory version,
            uint256 chainId,
            address verifyingContract,
            ,
        ) = usd402.eip712Domain();

        bytes32 domainSeparator = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256(bytes(name)),
                keccak256(bytes(version)),
                chainId,
                verifyingContract
            )
        );

        bytes32 digest = keccak256(
            abi.encodePacked("\x19\x01", domainSeparator, structHash)
        );

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(user1PrivateKey, digest);

        vm.prank(user2);
        usd402.receiveWithAuthorization(
            user1Signer, user2, value, validAfter, validBefore, nonce, v, r, s
        );

        assertEq(usd402.balanceOf(treasury), expectedFee);
        assertEq(usd402.balanceOf(user2), expectedAmountToReceiver);
        assertEq(usd402.balanceOf(user1Signer), 900 * 1e18);
    }
}
