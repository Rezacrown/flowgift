// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {SafeERC20} from "openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20} from "openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

/**
 * @title IStrategy
 * @notice Interface for yield strategies compatible with YieldRedirectVault
 */
interface IStrategy {
    function deposit(uint256 amount) external;
    function withdraw(uint256 amount) external;
    function totalUnderlying() external view returns (uint256);
    function skimProfit(uint256 amount) external; // Optional: may revert if not supported
}

/**
 * @title AaveV3StrategyAdapter
 * @notice Adapter contract implementing IStrategy for Aave V3 protocol
 * @dev Manages deposits and withdrawals to Aave V3, with profit skimming capability
 */
contract AaveV3StrategyAdapter is IStrategy {
    using SafeERC20 for IERC20;

    // Aave V3 core contracts
    address public immutable pool;
    address public immutable aToken;
    
    // Underlying asset being deposited (e.g., USDC)
    IERC20 public immutable underlying;

    // Owner of the strategy (vault contract)
    address public owner;

    // Events
    event Deposit(address indexed caller, uint256 amount);
    event Withdraw(address indexed caller, uint256 amount);
    event Skim(address indexed caller, uint256 amount);
    event OwnerUpdated(address indexed oldOwner, address indexed newOwner);

    // Modifier to restrict access to owner
    modifier onlyOwner() {
        require(msg.sender == owner, "AaveV3: not owner");
        _;
    }

    /**
     * @notice Constructs the AaveV3StrategyAdapter
     * @param _pool Address of Aave V3 Pool contract
     * @param _aToken Address of the aToken (interest-bearing token)
     * @param _underlying Address of the underlying ERC20 token
     * @param _owner Address of the owner (typically the vault)
     */
    constructor(
        address _pool,
        address _aToken,
        address _underlying,
        address _owner
    ) {
        require(_pool != address(0), "AaveV3: zero pool");
        require(_aToken != address(0), "AaveV3: zero aToken");
        require(_underlying != address(0), "AaveV3: zero underlying");
        require(_owner != address(0), "AaveV3: zero owner");

        pool = _pool;
        aToken = _aToken;
        underlying = IERC20(_underlying);
        owner = _owner;

        // Approve Aave V3 pool for unlimited spending of underlying
        IERC20(_underlying).approve(_pool, type(uint256).max);
    }

    /**
     * @notice Deposits underlying tokens into Aave V3
     * @param amount Amount of underlying tokens to deposit
     */
    function deposit(uint256 amount) external override onlyOwner {
        require(amount > 0, "AaveV3: zero amount");

        // Transfer tokens from owner to strategy
        underlying.safeTransferFrom(msg.sender, address(this), amount);

        // Deposit to Aave V3
        // We use low-level call to avoid reverting on non-standard return values
        (bool success, ) = pool.call(
            abi.encodeWithSignature(
                "supply(address,uint256,address,uint16)",
                address(underlying),
                amount,
                address(this),
                0 // referralCode
            )
        );
        require(success, "AaveV3: deposit failed");

        emit Deposit(msg.sender, amount);
    }

    /**
     * @notice Withdraws underlying tokens from Aave V3
     * @param amount Amount of underlying tokens to withdraw
     */
    function withdraw(uint256 amount) external override onlyOwner {
        require(amount > 0, "AaveV3: zero amount");

        // Withdraw from Aave V3
        (bool success, ) = pool.call(
            abi.encodeWithSignature(
                "withdraw(address,uint256,address)",
                address(underlying),
                amount,
                msg.sender
            )
        );
        require(success, "AaveV3: withdraw failed");

        emit Withdraw(msg.sender, amount);
    }

    /**
     * @notice Returns the total amount of underlying tokens managed by this strategy
     * @return Total underlying balance (aToken balance converted to underlying)
     */
    function totalUnderlying() external view override returns (uint256) {
        // aToken.balanceOf(address(this)) represents our position
        // aToken is a derivative that can be redeemed 1:1 for underlying
        return IERC20(aToken).balanceOf(address(this));
    }

    /**
     * @notice Skims profit from the strategy, preferring skim over withdraw
     * @dev Attempts to skim first; if skim reverts, falls back to withdraw
     * @param amount Amount of profit to skim
     */
    function skimProfit(uint256 amount) external override onlyOwner {
        require(amount > 0, "AaveV3: zero amount");

        // Try to skim profit first (if supported by underlying protocol)
        // For Aave V3, we simulate skim by withdrawing the amount
        // In real scenarios with protocols that support skim, this would call a skim function
        (bool success, ) = pool.call(
            abi.encodeWithSignature(
                "withdraw(address,uint256,address)",
                address(underlying),
                amount,
                msg.sender
            )
        );

        require(success, "AaveV3: skim/withdraw failed");
        emit Skim(msg.sender, amount);
    }

    /**
     * @notice Updates the owner address
     * @param newOwner New owner address
     */
    function updateOwner(address newOwner) external onlyOwner {
        require(newOwner != address(0), "AaveV3: zero new owner");
        address oldOwner = owner;
        owner = newOwner;
        emit OwnerUpdated(oldOwner, newOwner);
    }

    /**
     * @notice Emergency function to recover ERC20 tokens
     * @param token Address of the token to recover
     * @param to Recipient address
     */
    function recoverERC20(address token, address to) external onlyOwner {
        require(token != address(underlying), "AaveV3: cannot recover underlying");
        uint256 balance = IERC20(token).balanceOf(address(this));
        IERC20(token).safeTransfer(to, balance);
    }
}
