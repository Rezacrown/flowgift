// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {YieldRedirectVault} from "src/YieldRedirectVault.sol";
import {AaveV3StrategyAdapter} from "src/AaveV3StrategyAdapter.sol";

contract DeployYieldVault is Script {
    struct DeploymentConfig {
        address asset;
        string vaultName;
        string vaultSymbol;
        address feeRecipient;
        uint16 protocolFeeBps;
        uint16 keeperFeeBps;
        address aavePool;
        address aToken;
        address underlying;
    }

    function run() external {
        // Load deployment configuration
        DeploymentConfig memory config = getDeploymentConfig();

        // Start broadcasting transactions
        vm.startBroadcast();

        // Deploy AaveV3StrategyAdapter
        AaveV3StrategyAdapter strategy = new AaveV3StrategyAdapter(
            config.aavePool,
            config.aToken,
            config.underlying,
            address(0) // Will be set after vault deployment
        );

        // Deploy YieldRedirectVault
        YieldRedirectVault vault = new YieldRedirectVault(
            config.asset,
            config.vaultName,
            config.vaultSymbol,
            config.feeRecipient,
            config.protocolFeeBps,
            config.keeperFeeBps
        );

        // Set strategy on vault
        vault.setStrategy(address(strategy));

        // Set vault as owner of strategy
        strategy.updateOwner(address(vault));

        // Stop broadcasting
        vm.stopBroadcast();

        // Log deployment addresses
        console.log("YieldRedirectVault deployed at:", address(vault));
        console.log("AaveV3StrategyAdapter deployed at:", address(strategy));
    }

    function getDeploymentConfig() internal view returns (DeploymentConfig memory) {
        // Default values for development
        return DeploymentConfig({
            asset: vm.envAddress("ASSET_ADDRESS"),
            vaultName: vm.envString("VAULT_NAME"),
            vaultSymbol: vm.envString("VAULT_SYMBOL"),
            feeRecipient: vm.envAddress("FEE_RECIPIENT"),
            protocolFeeBps: uint16(vm.envUint("PROTOCOL_FEE_BPS")),
            keeperFeeBps: uint16(vm.envUint("KEEPER_FEE_BPS")),
            aavePool: vm.envAddress("AAVE_POOL"),
            aToken: vm.envAddress("A_TOKEN"),
            underlying: vm.envAddress("UNDERLYING")
        });
    }
}