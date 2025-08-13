// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ERC20} from "openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import {SafeERC20} from "openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20} from "openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import {ReentrancyGuard} from "openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";
import {Ownable} from "openzeppelin-contracts/contracts/access/Ownable.sol";

/**
 * @title YieldRedirectVault
 * @notice A vault that redirects yield to a designated beneficiary while keeping principal with depositor.
 * Shares represent principal only (share price ~ 1).
 */
contract YieldRedirectVault is ERC20, ReentrancyGuard, Ownable {
    using SafeERC20 for IERC20;

    // ========== EVENTS ==========
    event Deposit(address indexed user, address indexed beneficiary, uint256 assets, uint256 shares);
    event Withdraw(address indexed user, uint256 assets, uint256 shares);
    event Harvest(uint256 profit, uint256 distributed, uint256 protocolFee, uint256 keeperFee);
    event BeneficiaryUpdated(address indexed user, address indexed oldB, address indexed newB);
    event Claimed(address indexed beneficiary, uint256 amount);
    event StrategyUpdated(address indexed newStrategy);

    // ========== STRUCTS ==========
    struct UserCheckpoint {
        uint256 accYieldPerWeight;
        uint256 weight;
    }

    // ========== CONSTANTS ==========
    uint256 private constant ACC_SCALE = 1e18;

    // ========== EXTERNAL CONTRACTS ==========
    IERC20 public immutable asset;
    address public strategy;

    // ========== ACCOUNTING ==========
    uint256 public principalTracked;
    uint256 public accYieldPerWeight;

    // ========== FEES ==========
    uint16 public protocolFeeBps; // 10000 = 100%
    uint16 public keeperFeeBps;
    address public feeRecipient;

    // ========== USER DATA ==========
    mapping(address => address) public beneficiaryOf;
    mapping(address => uint256) public weightOf;
    mapping(address => uint256) public accOf;
    mapping(address => uint256) public unclaimed;

    // ========== MODIFIERS ==========
    modifier onlyEOA() {
        require(msg.sender == tx.origin, "Vault: EOA only");
        _;
    }

    // ========== CONSTRUCTOR ==========
    constructor(
        IERC20 _asset,
        string memory name,
        string memory symbol,
        address _feeRecipient,
        uint16 _protocolFeeBps,
        uint16 _keeperFeeBps
    ) ERC20(name, symbol) Ownable(msg.sender) {
        asset = _asset;
        feeRecipient = _feeRecipient;
        protocolFeeBps = _protocolFeeBps;
        keeperFeeBps = _keeperFeeBps;

        // Validate fee caps: protocol <= 20%, keeper <= 5%
        require(_protocolFeeBps <= 2000, "Vault: protocol fee too high");
        require(_keeperFeeBps <= 500, "Vault: keeper fee too high");
    }

    // ========== VIEWS ==========
    /**
     * @notice Total assets under management (only principal)
     */
    function totalAssets() public view returns (uint256) {
        return principalTracked;
    }

    /**
     * @notice Convert assets to shares (1:1 with principal)
     */
    function convertToShares(uint256 assets) public view returns (uint256) {
        return assets;
    }

    /**
     * @notice Convert shares to assets (1:1 with principal)
     */
    function convertToAssets(uint256 shares) public view returns (uint256) {
        return shares;
    }

    /**
     * @notice Calculate claimable yield for a beneficiary
     */
    function claimable(address beneficiary) public view returns (uint256) {
        return unclaimed[beneficiary];
    }

    // ========== EXTERNAL FUNCTIONS ==========
    /**
     * @notice Deposit assets and specify beneficiary for yield
     * @param assets Amount of assets to deposit
     * @param receiver Address to receive shares
     * @param beneficiary Address that will receive yield
     */
    function deposit(
        uint256 assets,
        address receiver,
        address beneficiary
    ) external nonReentrant returns (uint256 shares) {
        require(assets > 0, "Vault: zero assets");
        require(receiver != address(0), "Vault: zero receiver");
        require(beneficiary != address(0), "Vault: zero beneficiary");

        shares = assets; // 1:1 with principal

        // Update accounting
        _checkpoint(msg.sender);

        // Transfer assets
        asset.safeTransferFrom(msg.sender, address(this), assets);
        principalTracked += assets;

        // Mint shares
        _mint(receiver, shares);

        // Set beneficiary
        beneficiaryOf[receiver] = beneficiary;

        // Update weight
        weightOf[receiver] += shares;

        emit Deposit(msg.sender, beneficiary, assets, shares);
    }

    /**
     * @notice Withdraw assets
     * @param assets Amount of assets to withdraw
     * @param receiver Address to receive assets
     * @param owner Owner of shares
     */
    function withdraw(
        uint256 assets,
        address receiver,
        address owner
    ) external nonReentrant returns (uint256 shares) {
        require(assets > 0, "Vault: zero assets");
        require(receiver != address(0), "Vault: zero receiver");
        require(owner != address(0), "Vault: zero owner");

        shares = assets; // 1:1 with principal

        // Update accounting
        _checkpoint(owner);

        // Burn shares
        _burn(owner, shares);

        // Update weight
        weightOf[owner] -= shares;

        // Transfer assets
        principalTracked -= assets;
        asset.safeTransfer(receiver, assets);

        emit Withdraw(owner, assets, shares);
    }

    /**
     * @notice Update beneficiary for yield
     */
    function updateBeneficiary(address newB) external {
        require(newB != address(0), "Vault: zero beneficiary");

        address oldB = beneficiaryOf[msg.sender];
        require(oldB != newB, "Vault: same beneficiary");

        _checkpoint(msg.sender);
        beneficiaryOf[msg.sender] = newB;

        emit BeneficiaryUpdated(msg.sender, oldB, newB);
    }

    /**
     * @notice Harvest yield from strategy and distribute to beneficiaries
     */
    function harvest() external nonReentrant returns (uint256 profit) {
        require(strategy != address(0), "Vault: no strategy");

        uint256 before = asset.balanceOf(address(this));
        // Call strategy to realize profit
        // This assumes strategy has logic to withdraw profit
        // In production, this would call strategy.withdraw(profit) or skim()
        profit = asset.balanceOf(address(this)) - before; // Simplified for now

        if (profit == 0) {
            emit Harvest(0, 0, 0, 0);
            return 0;
        }

        // Calculate fees
        uint256 protocolFee = (profit * protocolFeeBps) / 10000;
        uint256 keeperFee = (profit * keeperFeeBps) / 10000;
        uint256 distributed = profit - protocolFee - keeperFee;

        // Update global accumulator
        accYieldPerWeight += (distributed * ACC_SCALE) / totalSupply();

        // Transfer fees
        if (protocolFee > 0) {
            asset.safeTransfer(feeRecipient, protocolFee);
        }
        if (keeperFee > 0) {
            asset.safeTransfer(msg.sender, keeperFee); // Keeper gets fee
        }

        emit Harvest(profit, distributed, protocolFee, keeperFee);
    }

    /**
     * @notice Claim accumulated yield
     */
    function claim(address to) external nonReentrant {
        require(to != address(0), "Vault: zero address");

        uint256 amount = unclaimed[msg.sender];
        require(amount > 0, "Vault: no yield to claim");

        unclaimed[msg.sender] = 0;
        asset.safeTransfer(to, amount);

        emit Claimed(msg.sender, amount);
    }

    // ========== ADMIN FUNCTIONS ==========
    /**
     * @notice Set strategy contract
     */
    function setStrategy(address _strategy) external onlyOwner {
        strategy = _strategy;
        emit StrategyUpdated(_strategy);
    }

    /**
     * @notice Set fee parameters
     */
    function setFees(
        address _feeRecipient,
        uint16 _protocolFeeBps,
        uint16 _keeperFeeBps
    ) external onlyOwner {
        require(_feeRecipient != address(0), "Vault: zero fee recipient");
        require(_protocolFeeBps <= 2000, "Vault: protocol fee too high");
        require(_keeperFeeBps <= 500, "Vault: keeper fee too high");

        feeRecipient = _feeRecipient;
        protocolFeeBps = _protocolFeeBps;
        keeperFeeBps = _keeperFeeBps;
    }

    // ========== INTERNAL FUNCTIONS ==========
    /**
     * @notice Update user's accumulator checkpoint
     */
    function _checkpoint(address user) internal {
        uint256 userWeight = weightOf[user];
        if (userWeight == 0) {
            return;
        }

        // Accrue pending yield to user
        uint256 accDelta = accYieldPerWeight - accOf[user];
        if (accDelta > 0) {
            uint256 yield = (userWeight * accDelta) / ACC_SCALE;
            unclaimed[beneficiaryOf[user]] += yield;
        }

        // Update checkpoint
        accOf[user] = accYieldPerWeight;
    }
}