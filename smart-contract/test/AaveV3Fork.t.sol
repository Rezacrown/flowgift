// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import "forge-std/Test.sol";
import {StdCheats} from "forge-std/StdCheats.sol";

contract AaveV3ForkTest is Test {
    // Address USDC di mainnet
    address private constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    
    // Address Aave V3 Pool di mainnet
    address private constant AAVE_V3_POOL = 0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2;
    
    // Address Aave V3 PoolDataProvider di mainnet
    address private constant AAVE_V3_DATA_PROVIDER = 0x7B4EB56E7CD4b454BA8ff71E4518426369a138a3;
    
    // Address Aave V3 IncentivesController di mainnet
    address private constant AAVE_INCENTIVES_CONTROLLER = 0x8164Cc6584399A88626663F5E8042a22f7B9D3fC;
    
    // Alamat pengguna untuk simulasi
    address private user = makeAddr("user");
    
    // Token USDC interface
    IERC20 private usdc;
    
    // Interface Aave V3 Pool
    IPool private pool;
    
    // Interface Aave V3 PoolDataProvider
    IPoolDataProvider private dataProvider;
    
    // Interface Aave V3 IncentivesController
    IIncentivesController private incentivesController;
    
    // Setup environment dengan mainnet fork
    function setUp() public {
        // Lakukan mainnet fork
        vm.createSelectFork("mainnet", 20_000_000); // Gunakan block number yang stabil
        
        // Inisialisasi interface kontrak
        usdc = IERC20(USDC);
        pool = IPool(AAVE_V3_POOL);
        dataProvider = IPoolDataProvider(AAVE_V3_DATA_PROVIDER);
        incentivesController = IIncentivesController(AAVE_INCENTIVES_CONTROLLER);
        
        // Dapatkan USDC dari mainnet (gunakan DAI sebagai proxy karena USDC tidak bisa diambil langsung)
        // Kita akan minta USDC dari salah satu holder besar di mainnet
        address usdcHolder = 0x28C6c06298d514Db089934071355E5743d48a8c2; // Binance 8
        vm.prank(usdcHolder);
        usdc.transfer(address(this), 100_000 * 1e6); // Transfer 100k USDC (dengan 6 decimals)
        
        // Approve USDC ke Aave V3 Pool
        usdc.approve(AAVE_V3_POOL, type(uint256).max);
    }
    
    // Interface untuk USDC
    interface IERC20 {
        function balanceOf(address account) external view returns (uint256);
        function transfer(address recipient, uint256 amount) external returns (bool);
        function approve(address spender, uint256 amount) external returns (bool);
        function decimals() external view returns (uint8);
    }
    
    // Interface untuk Aave V3 Pool
    interface IPool {
        function supply(address asset, uint256 amount, address onBehalfOf, uint16 referralCode) external;
        function withdraw(address asset, uint256 amount, address to) external returns (uint256);
        function getReserveData(address asset) external view returns (
            uint256 configuration,
            uint128 liquidityIndex,
            uint128 variableBorrowIndex,
            uint128 currentLiquidityRate,
            uint128 currentVariableBorrowRate,
            uint128 currentStableBorrowRate,
            uint40 lastUpdateTimestamp,
            address aTokenAddress,
            address stableDebtTokenAddress,
            address variableDebtTokenAddress,
            address interestRateStrategyAddress,
            uint8 id
        );
    }
    
    // Interface untuk Aave V3 PoolDataProvider
    interface IPoolDataProvider {
        function getReserveTokensAddresses(address asset) external view returns (
            address aTokenAddress,
            address stableDebtTokenAddress,
            address variableDebtTokenAddress
        );
    }
    
    // Interface untuk Aave V3 IncentivesController
    interface IIncentivesController {
        function getRewardsBalance(address[] calldata assets, address user) external view returns (uint256);
        function claimRewards(address[] calldata assets, uint256 amount, address to) external returns (uint256);
    }
    
    // Test untuk skenario akumulasi yield
    function test_AccumulateYield() public {
        uint256 initialUSDC = usdc.balanceOf(address(this));
        console.log("Initial USDC balance:", initialUSDC / 1e6);
        
        // Supply USDC ke Aave V3
        uint256 supplyAmount = 10_000 * 1e6; // 10k USDC
        pool.supply(USDC, supplyAmount, address(this), 0);
        
        // Dapatkan alamat aUSDC
        (address aUSDC,,) = dataProvider.getReserveTokensAddresses(USDC);
        
        // Simulasikan berlalunya waktu untuk akumulasi yield
        vm.warp(block.timestamp + 30 days); // 30 hari
        
        // Cek saldo aUSDC setelah yield terakumulasi
        uint256 aUSDCBalance = IERC20(aUSDC).balanceOf(address(this));
        console.log("aUSDC balance after 30 days:", aUSDCBalance / 1e6);
        
        // Pastikan kita mendapatkan yield (aUSDC balance > jumlah yang disupply)
        assertTrue(aUSDCBalance > supplyAmount, "Yield should be accumulated");
    }
    
    // Test untuk skenario harvest
    function test_HarvestYield() public {
        // Supply USDC ke Aave V3
        uint256 supplyAmount = 10_000 * 1e6; // 10k USDC
        pool.supply(USDC, supplyAmount, address(this), 0);
        
        // Simulasikan berlalunya waktu untuk akumulasi yield
        vm.warp(block.timestamp + 30 days); // 30 hari
        
        // Dapatkan alamat aUSDC
        (address aUSDC,,) = dataProvider.getReserveTokensAddresses(USDC);
        
        // Cek rewards balance sebelum harvest
        address[] memory assets = new address[](1);
        assets[0] = aUSDC;
        uint256 rewardsBefore = incentivesController.getRewardsBalance(assets, address(this));
        console.log("Rewards balance before harvest:", rewardsBefore / 1e18);
        
        // Harvest rewards
        uint256 harvested = incentivesController.claimRewards(assets, type(uint256).max, address(this));
        console.log("Harvested rewards:", harvested / 1e18);
        
        // Pastikan kita mendapatkan rewards
        assertTrue(harvested > 0, "Should harvest rewards");
        assertTrue(harvested == rewardsBefore, "Harvested amount should equal rewards balance");
    }
    
    // Test untuk skenario claim oleh beneficiary
    function test_ClaimByBeneficiary() public {
        // Supply USDC ke Aave V3
        uint256 supplyAmount = 10_000 * 1e6; // 10k USDC
        pool.supply(USDC, supplyAmount, address(this), 0);
        
        // Simulasikan berlalunya waktu untuk akumulasi yield
        vm.warp(block.timestamp + 30 days); // 30 hari
        
        // Dapatkan alamat aUSDC
        (address aUSDC,,) = dataProvider.getReserveTokensAddresses(USDC);
        
        // Cek rewards balance
        address[] memory assets = new address[](1);
        assets[0] = aUSDC;
        uint256 rewardsBalance = incentivesController.getRewardsBalance(assets, address(this));
        console.log("Rewards balance:", rewardsBalance / 1e18);
        
        // Simulasikan claim oleh beneficiary
        uint256 beneficiaryInitialBalance = usdc.balanceOf(user);
        
        // Harvest rewards ke beneficiary
        uint256 harvested = incentivesController.claimRewards(assets, type(uint256).max, user);
        console.log("Harvested rewards to beneficiary:", harvested / 1e18);
        
        // Pastikan beneficiary menerima rewards
        uint256 beneficiaryFinalBalance = usdc.balanceOf(user);
        assertTrue(beneficiaryFinalBalance > beneficiaryInitialBalance, "Beneficiary should receive rewards");
        assertEq(beneficiaryFinalBalance - beneficiaryInitialBalance, harvested, "Beneficiary should receive exact harvested amount");
    }
}