// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {YieldRedirectVault} from "../src/YieldRedirectVault.sol";
import {AaveV3StrategyAdapter} from "../src/AaveV3StrategyAdapter.sol";

contract MockERC20 is Test {
    string public name;
    string public symbol;
    uint8 public constant decimals = 18;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    constructor(string memory _name, string memory _symbol) {
        name = _name;
        symbol = _symbol;
    }

    function mint(address to, uint256 value) external {
        balanceOf[to] += value;
    }

    function approve(address spender, uint256 value) external returns (bool) {
        allowance[msg.sender][spender] = value;
        return true;
    }

    function transfer(address to, uint256 value) external returns (bool) {
        balanceOf[msg.sender] -= value;
        balanceOf[to] += value;
        return true;
    }

    function transferFrom(address from, address to, uint256 value) external returns (bool) {
        allowance[from][msg.sender] -= value;
        balanceOf[from] -= value;
        balanceOf[to] += value;
        return true;
    }
}

contract YieldRedirectVaultTest is Test {
    YieldRedirectVault public vault;
    AaveV3StrategyAdapter public strategy;
    MockERC20 public asset;
    address public feeRecipient = address(0xfee);
    address public keeper = address(0xkeeper);
    address public user1 = address(0x1);
    address public user2 = address(0x2);
    address public beneficiary1 = address(0xb1);
    address public beneficiary2 = address(0xb2);

    function setUp() public {
        asset = new MockERC20("Test Token", "TST");
        vault = new YieldRedirectVault(
            IERC20(address(asset)),
            "Yield Redirect Vault",
            "YRV",
            feeRecipient,
            1000, // 10% protocol fee
            100   // 1% keeper fee
        );
        strategy = new AaveV3StrategyAdapter(
            address(0xpool), // mock pool
            address(0xaToken), // mock aToken
            address(asset),
            address(vault)
        );
        vault.setStrategy(address(strategy));

        // Fund users
        asset.mint(user1, 1000 ether);
        asset.mint(user2, 1000 ether);
        vm.deal(user1, 10 ether);
        vm.deal(user2, 10 ether);
    }

    // ========== UNIT TESTS ==========

    // Test deposit and withdraw for single user
    function testDepositWithdrawSingleUser() public {
        vm.startPrank(user1);
        asset.approve(address(vault), 100 ether);
        uint256 shares = vault.deposit(100 ether, user1, beneficiary1);
        assertEq(shares, 100 ether);
        assertEq(vault.balanceOf(user1), 100 ether);
        assertEq(vault.beneficiaryOf(user1), beneficiary1);
        assertEq(vault.weightOf(user1), 100 ether);
        assertEq(vault.totalAssets(), 100 ether);
        assertEq(asset.balanceOf(address(vault)), 100 ether);

        uint256 assets = vault.withdraw(50 ether, user1, user1);
        assertEq(assets, 50 ether);
        assertEq(vault.balanceOf(user1), 50 ether);
        assertEq(vault.weightOf(user1), 50 ether);
        assertEq(vault.totalAssets(), 50 ether);
        assertEq(asset.balanceOf(user1), 50 ether);
        vm.stopPrank();
    }

    // Test deposit and withdraw for multiple users
    function testDepositWithdrawMultiUser() public {
        vm.startPrank(user1);
        asset.approve(address(vault), 100 ether);
        vault.deposit(100 ether, user1, beneficiary1);
        vm.stopPrank();

        vm.startPrank(user2);
        asset.approve(address(vault), 200 ether);
        vault.deposit(200 ether, user2, beneficiary2);
        vm.stopPrank();

        assertEq(vault.totalSupply(), 300 ether);
        assertEq(vault.totalAssets(), 300 ether);
        assertEq(vault.weightOf(user1), 100 ether);
        assertEq(vault.weightOf(user2), 200 ether);

        vm.startPrank(user1);
        vault.withdraw(50 ether, user1, user1);
        vm.stopPrank();

        assertEq(vault.totalSupply(), 250 ether);
        assertEq(vault.totalAssets(), 250 ether);
        assertEq(vault.weightOf(user1), 50 ether);
    }

    // Test beneficiary change with shares
    function testBeneficiaryChangeWithShares() public {
        vm.startPrank(user1);
        asset.approve(address(vault), 100 ether);
        vault.deposit(100 ether, user1, beneficiary1);
        vault.updateBeneficiary(beneficiary2);
        assertEq(vault.beneficiaryOf(user1), beneficiary2);
        vm.stopPrank();
    }

    // Test beneficiary change without shares (should revert)
    function testBeneficiaryChangeSameBeneficiary() public {
        vm.startPrank(user1);
        asset.approve(address(vault), 100 ether);
        vault.deposit(100 ether, user1, beneficiary1);
        vm.expectRevert(bytes("Vault: same beneficiary"));
        vault.updateBeneficiary(beneficiary1);
        vm.stopPrank();
    }

    // Test harvest with no profit (no-op)
    function testHarvestNoProfit() public {
        vm.startPrank(user1);
        asset.approve(address(vault), 100 ether);
        vault.deposit(100 ether, user1, beneficiary1);
        vm.stopPrank();

        uint256 before = asset.balanceOf(address(vault));
        uint256 profit = vault.harvest();
        assertEq(profit, 0);
        assertEq(asset.balanceOf(address(vault)), before);
        assertEq(vault.accYieldPerWeight(), 0);
    }

    // Test harvest with profit: fee split, accumulator, rounding
    function testHarvestWithProfit() public {
        vm.startPrank(user1);
        asset.approve(address(vault), 100 ether);
        vault.deposit(100 ether, user1, beneficiary1);
        vm.stopPrank();

        // Simulate profit in strategy
        asset.mint(address(strategy), 10 ether);
        // In real scenario, strategy would have earned yield
        // For test, we simulate by increasing balance of vault's asset
        // This would happen when strategy.withdraw(profit) is called
        // But in our simplified version, harvest() calculates profit from balance difference
        // So we need to transfer profit to vault
        asset.mint(address(vault), 10 ether);

        uint256 profit = vault.harvest();
        assertEq(profit, 10 ether);

        uint256 protocolFee = (10 ether * 1000) / 10000; // 10%
        uint256 keeperFee = (10 ether * 100) / 10000; // 1%
        uint256 distributed = 10 ether - protocolFee - keeperFee;

        assertEq(asset.balanceOf(feeRecipient), protocolFee);
        assertEq(asset.balanceOf(keeper), keeperFee);
        // Check accumulator increased
        assertEq(vault.accYieldPerWeight(), (distributed * 1e18) / 100 ether);
    }

    // Test claim before harvest (should revert)
    function testClaimBeforeHarvest() public {
        vm.startPrank(user1);
        asset.approve(address(vault), 100 ether);
        vault.deposit(100 ether, user1, beneficiary1);
        vm.expectRevert(bytes("Vault: no yield to claim"));
        vault.claim(user1);
        vm.stopPrank();
    }

    // Test claim after multiple harvests
    function testClaimAfterMultipleHarvests() public {
        vm.startPrank(user1);
        asset.approve(address(vault), 100 ether);
        vault.deposit(100 ether, user1, beneficiary1);
        vm.stopPrank();

        // First harvest
        asset.mint(address(vault), 5 ether);
        vault.harvest();

        // Second harvest
        asset.mint(address(vault), 5 ether);
        vault.harvest();

        // Claim should get total distributed yield
        uint256 distributed1 = (5 ether * 9000) / 10000; // 90% after fees
        uint256 distributed2 = (5 ether * 9000) / 10000;
        uint256 totalDistributed = distributed1 + distributed2;

        uint256 before = asset.balanceOf(beneficiary1);
        vault.claim(beneficiary1);
        uint256 after = asset.balanceOf(beneficiary1);
        assertEq(after - before, totalDistributed);
    }

    // Test edge case: beneficiary = 0x0 (should revert)
    function testDepositBeneficiaryZero() public {
        vm.startPrank(user1);
        asset.approve(address(vault), 100 ether);
        vm.expectRevert(bytes("Vault: zero beneficiary"));
        vault.deposit(100 ether, user1, address(0));
        vm.stopPrank();
    }

    // Test edge case: dust deposit
    function testDustDeposit() public {
        vm.startPrank(user1);
        asset.approve(address(vault), 1);
        uint256 shares = vault.deposit(1, user1, beneficiary1);
        assertEq(shares, 1);
        assertEq(vault.balanceOf(user1), 1);
        vm.stopPrank();
    }

    // Test edge case: withdraw all
    function testWithdrawAll() public {
        vm.startPrank(user1);
        asset.approve(address(vault), 100 ether);
        vault.deposit(100 ether, user1, beneficiary1);
        uint256 assets = vault.withdraw(100 ether, user1, user1);
        assertEq(assets, 100 ether);
        assertEq(vault.balanceOf(user1), 0);
        assertEq(vault.weightOf(user1), 0);
        assertEq(vault.totalAssets(), 0);
        vm.stopPrank();
    }

    // Test edge case: many users -> one beneficiary
    function testManyUsersOneBeneficiary() public {
        address commonBeneficiary = address(0xb);
        vm.startPrank(user1);
        asset.approve(address(vault), 100 ether);
        vault.deposit(100 ether, user1, commonBeneficiary);
        vm.stopPrank();

        vm.startPrank(user2);
        asset.approve(address(vault), 200 ether);
        vault.deposit(200 ether, user2, commonBeneficiary);
        vm.stopPrank();

        // Both users have same beneficiary
        assertEq(vault.beneficiaryOf(user1), commonBeneficiary);
        assertEq(vault.beneficiaryOf(user2), commonBeneficiary);

        // Simulate profit
        asset.mint(address(vault), 30 ether);
        vault.harvest();

        // Claim should get total distributed yield
        uint256 distributed = (30 ether * 9000) / 10000; // 90% after fees
        uint256 before = asset.balanceOf(commonBeneficiary);
        vm.prank(commonBeneficiary);
        vault.claim(commonBeneficiary);
        uint256 after = asset.balanceOf(commonBeneficiary);
        assertEq(after - before, distributed);
    }

    // ========== INVARIANT TESTS ==========

    function invariant_SumWeightsEqualsTotalSupply() public {
        uint256 sumWeights = 0;
        sumWeights += vault.weightOf(user1);
        sumWeights += vault.weightOf(user2);
        assertEq(sumWeights, vault.totalSupply());
    }

    function invariant_TotalAssetsEqualsPrincipalTracked() public {
        assertEq(vault.totalAssets(), vault.principalTracked());
    }

    function invariant_NoShareInflationOnHarvest() public {
        uint256 totalSupplyBefore = vault.totalSupply();
        vault.harvest();
        uint256 totalSupplyAfter = vault.totalSupply();
        assertEq(totalSupplyBefore, totalSupplyAfter);
    }
}