## FlowGift Yield-Redirected Vault

A production-ready smart contract system that redirects yield to a designated beneficiary while keeping the principal with the depositor. The vault uses ERC20 shares with ERC4626-like semantics but with custom totalAssets accounting.

### Architecture

The system consists of two main components:

1. **YieldRedirectVault**: The main vault contract that manages deposits, withdrawals, and yield distribution.
2. **AaveV3StrategyAdapter**: A strategy adapter that interfaces with Aave V3 to generate yield.

### Key Features

- **Principal-only accounting**: Share price remains ~1, with yield tracked separately
- **Global accumulator**: `accYieldPerWeight` tracks yield distribution
- **Beneficiary routing**: Each user can designate a beneficiary for their yield
- **Checkpointing**: Checkpoints on deposit, withdraw, and beneficiary changes
- **Fee mechanism**: Protocol and keeper fees on profit (configurable in BPS)
- **Claimable yield**: Beneficiaries can claim their accumulated yield

### Storage Layout

| Variable | Type | Description |
|--------|------|-------------|
| `asset` | IERC20 | The underlying asset (e.g., USDC) |
| `strategy` | address | The strategy contract address |
| `principalTracked` | uint256 | Total principal deposited (excludes yield) |
| `accYieldPerWeight` | uint256 | Global accumulator for yield per weight (1e18 scale) |
| `protocolFeeBps` | uint16 | Protocol fee in basis points (max 20%) |
| `keeperFeeBps` | uint16 | Keeper fee in basis points (max 5%) |
| `feeRecipient` | address | Address receiving protocol fees |
| `beneficiaryOf` | mapping(address=>address) | User's designated yield beneficiary |
| `weightOf` | mapping(address=>uint256) | User's share weight |
| `accOf` | mapping(address=>uint256) | User's last accumulator checkpoint |
| `unclaimed` | mapping(address=>uint256) | Unclaimed yield balance per beneficiary |

### Security Notes

- **Reentrancy Protection**: Uses OpenZeppelin's ReentrancyGuard
- **Safe ERC20**: Uses SafeERC20 for all token transfers
- **Checks-Effects-Interactions**: Follows the pattern in all external functions
- **Fee Caps**: Protocol fee capped at 20%, keeper fee at 5%
- **Strategy Risk**: The system depends on the liquidity and solvency of the underlying strategy. If the strategy cannot withdraw funds, yield cannot be harvested.

### Usage

#### Deployment

```shell
# Copy environment file and fill in values
cp script/.env.example script/.env

# Deploy to target network
source script/.env && forge script script/DeployYieldVault.s.sol:DeployYieldVault --broadcast --verify -vvv
```

#### Testing

```shell
# Run unit tests
forge test

# Run fork tests (requires mainnet RPC)
forge test --fork-url $MAINNET_RPC_URL -vvv
```

### Foundry

**Foundry is a blazing fast, portable and modular toolkit for Ethereum application development written in Rust.**

Foundry consists of:

-   **Forge**: Ethereum testing framework (like Truffle, Hardhat and DappTools).
-   **Cast**: Swiss army knife for interacting with EVM smart contracts, sending transactions and getting chain data.
-   **Anvil**: Local Ethereum node, akin to Ganache, Hardhat Network.
-   **Chisel**: Fast, utilitarian, and verbose solidity REPL.

## Documentation

https://book.getfoundry.sh/

## Usage

### Build

```shell
$ forge build
```

### Test

```shell
$ forge test
```

### Format

```shell
$ forge fmt
```

### Gas Snapshots

```shell
$ forge snapshot
```

### Anvil

```shell
$ anvil
```

### Deploy

```shell
$ forge script script/Counter.s.sol:CounterScript --rpc-url <your_rpc_url> --private-key <your_private_key>
```

### Cast

```shell
$ cast <subcommand>
```

### Help

```shell
$ forge --help
$ anvil --help
$ cast --help
