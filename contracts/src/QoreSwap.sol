// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IQorePay} from "./IQorePay.sol";

interface IERC20Minimal {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

interface IQoreStakeFee {
    function notifyReward(uint256 amount) external payable;
}

/// @title QoreSwap
/// @notice Constant-product AMM (x * y = k) between native QOR and qUSD
/// (QoreUSD mock stablecoin, 18 decimals) on the QoreChain diana testnet.
///
/// Fees (0.3% total on every swap, charged on the input):
/// - 0.2% stays in the pool (accrues to LPs via the constant-product curve).
/// - 0.1% goes to the staking pool (QoreStake.notifyReward) as REAL QOR.
///   * QOR -> qUSD swaps: the 0.1% QOR is forwarded to staking immediately.
///   * qUSD -> QOR swaps: the 0.1% is collected in qUSD (`pendingUsdFees`)
///     and anyone may call `sweepUsdFeesToStake()` to convert it through
///     the pool (fee-free, protocol's own conversion) and forward the QOR
///     to staking. Nothing is minted; fees are real value moved, not created.
///
/// Agent swaps: `agentSwapQorForUsd` / `agentSwapUsdForQor` let a linked
/// QorePay agent swap on a buyer's behalf, but ONLY inside that buyer's
/// QorePay link caps (perTxCap >= swap size in QOR terms, link not expired
/// / revoked) AND inside this contract's own per-agent daily margin-spend
/// tracker (same dayId pattern as QorePay: dayId = timestamp / 1 days,
/// daily limit = the link's dailyCap). The agent's own funds pay the swap;
/// QorePay's own spentToday is untouched (that tracker is invoice-only).
/// For qUSD -> QOR agent swaps the size in QOR terms is the spot value
/// (amountIn * qorReserve / usdReserve) at execution time.
///
/// LP shares are a minimal in-contract ledger (transferable via
/// `transferLp`); the first liquidity sets the price, later adds must
/// match the pool ratio (only the exact ratio amount of qUSD is pulled).
///
/// Testnet only. No mainnet, no real funds.
contract QoreSwap {
    uint256 public constant TOTAL_FEE_BPS = 30; // 0.3%
    uint256 public constant STAKE_FEE_BPS = 10; // 0.1% -> staking
    uint256 public constant POOL_FEE_BPS = 20; // 0.2% stays in pool
    uint256 public constant BPS = 10_000;

    IERC20Minimal public immutable qusd;
    IQorePay public immutable qorePay;
    IQoreStakeFee public immutable stake;

    uint256 public qorReserve;
    uint256 public usdReserve;

    /// qUSD-denominated 0.1% fees awaiting conversion to QOR for staking.
    uint256 public pendingUsdFees;

    /// LP shares (minimal ledger, 18-decimal-ish units from sqrt pricing).
    uint256 public totalLp;
    mapping(address => uint256) public lpBalance;

    struct DaySpend {
        uint256 spent;
        uint256 dayId;
    }
    /// buyer => agent => daily margin spend inside THIS contract.
    mapping(address => mapping(address => DaySpend)) public agentDaySpend;

    event LiquidityAdded(address indexed provider, uint256 qorAmount, uint256 usdAmount, uint256 shares);
    event LiquidityRemoved(address indexed provider, uint256 qorAmount, uint256 usdAmount, uint256 shares);
    event Swap(
        address indexed trader, bool qorToUsd, uint256 amountIn, uint256 amountOut, uint256 stakeFee
    );
    event UsdFeesSwept(uint256 usdAmount, uint256 qorOut);
    event LpTransferred(address indexed from, address indexed to, uint256 amount);

    error ZeroAmount();
    error NoLiquidity();
    error InsufficientUsd();
    error Slippage();
    error TransferFailed();
    error AgentNotLinked();
    error AgentRevoked();
    error AgentExpired();
    error OverPerTxCap();
    error OverDailyCap();

    bool private locked;
    modifier nonReentrant() {
        require(!locked, "reentrant");
        locked = true;
        _;
        locked = false;
    }

    constructor(address qusd_, address qorePay_, address stake_) {
        require(qusd_ != address(0) && qorePay_ != address(0) && stake_ != address(0), "zero address");
        qusd = IERC20Minimal(qusd_);
        qorePay = IQorePay(qorePay_);
        stake = IQoreStakeFee(stake_);
    }

    // ---- math ----

    function _sqrt(uint256 y) internal pure returns (uint256 z) {
        if (y > 3) {
            z = y;
            uint256 x = y / 2 + 1;
            while (x < z) {
                z = x;
                x = (y / x + x) / 2;
            }
        } else if (y != 0) {
            z = 1;
        }
    }

    /// Constant-product output for a fee-adjusted input.
    function _getAmountOut(uint256 amountInWithFee, uint256 reserveIn, uint256 reserveOut)
        internal
        pure
        returns (uint256)
    {
        return (amountInWithFee * reserveOut) / (reserveIn + amountInWithFee);
    }

    // ---- views ----

    function getReserves() external view returns (uint256 qor, uint256 usd) {
        return (qorReserve, usdReserve);
    }

    /// Spot price: qUSD per 1 QOR, 18 decimals.
    function spotPrice() public view returns (uint256) {
        if (qorReserve == 0) return 0;
        return (usdReserve * 1 ether) / qorReserve;
    }

    function quoteQorForUsd(uint256 amountIn) external view returns (uint256 amountOut, uint256 stakeFee) {
        if (qorReserve == 0 || usdReserve == 0) return (0, 0);
        stakeFee = (amountIn * STAKE_FEE_BPS) / BPS;
        uint256 effIn = amountIn - stakeFee;
        uint256 inWithFee = (effIn * (BPS - POOL_FEE_BPS)) / BPS;
        amountOut = _getAmountOut(inWithFee, qorReserve, usdReserve);
    }

    function quoteUsdForQor(uint256 amountIn) external view returns (uint256 amountOut, uint256 stakeFeeUsd) {
        if (qorReserve == 0 || usdReserve == 0) return (0, 0);
        stakeFeeUsd = (amountIn * STAKE_FEE_BPS) / BPS;
        uint256 effIn = amountIn - stakeFeeUsd;
        uint256 inWithFee = (effIn * (BPS - POOL_FEE_BPS)) / BPS;
        amountOut = _getAmountOut(inWithFee, usdReserve, qorReserve);
    }

    // ---- liquidity ----

    /// Add liquidity. First provider sets the price; later providers must
    /// supply qUSD matching the current ratio — only the exact ratio amount
    /// is pulled (pass >= required; the rest stays with you).
    function addLiquidity(uint256 usdAmount) external payable nonReentrant returns (uint256 shares) {
        if (msg.value == 0 || usdAmount == 0) revert ZeroAmount();
        uint256 usdUsed;
        if (totalLp == 0) {
            shares = _sqrt(msg.value * usdAmount);
            if (shares == 0) revert ZeroAmount();
            usdUsed = usdAmount;
        } else {
            uint256 requiredUsd = (msg.value * usdReserve) / qorReserve;
            if (usdAmount < requiredUsd) revert InsufficientUsd();
            usdUsed = requiredUsd;
            uint256 sharesQor = (msg.value * totalLp) / qorReserve;
            uint256 sharesUsd = (usdUsed * totalLp) / usdReserve;
            shares = sharesQor < sharesUsd ? sharesQor : sharesUsd;
            if (shares == 0) revert ZeroAmount();
        }
        if (!qusd.transferFrom(msg.sender, address(this), usdUsed)) revert TransferFailed();
        qorReserve += msg.value;
        usdReserve += usdUsed;
        totalLp += shares;
        lpBalance[msg.sender] += shares;
        emit LiquidityAdded(msg.sender, msg.value, usdUsed, shares);
    }

    function removeLiquidity(uint256 shares) external nonReentrant returns (uint256 qorOut, uint256 usdOut) {
        if (shares == 0 || lpBalance[msg.sender] < shares) revert ZeroAmount();
        qorOut = (shares * qorReserve) / totalLp;
        usdOut = (shares * usdReserve) / totalLp;
        lpBalance[msg.sender] -= shares;
        totalLp -= shares;
        qorReserve -= qorOut;
        usdReserve -= usdOut;
        (bool okQor,) = payable(msg.sender).call{value: qorOut}("");
        if (!okQor) revert TransferFailed();
        if (!qusd.transfer(msg.sender, usdOut)) revert TransferFailed();
        emit LiquidityRemoved(msg.sender, qorOut, usdOut, shares);
    }

    function transferLp(address to, uint256 amount) external returns (bool) {
        require(to != address(0), "zero to");
        require(lpBalance[msg.sender] >= amount, "insufficient LP");
        lpBalance[msg.sender] -= amount;
        lpBalance[to] += amount;
        emit LpTransferred(msg.sender, to, amount);
        return true;
    }

    // ---- swaps ----

    function _swapQorForUsd(address to, uint256 amountIn, uint256 minOut) internal returns (uint256 amountOut) {
        if (qorReserve == 0 || usdReserve == 0) revert NoLiquidity();
        uint256 stakeFee = (amountIn * STAKE_FEE_BPS) / BPS;
        uint256 effIn = amountIn - stakeFee;
        uint256 inWithFee = (effIn * (BPS - POOL_FEE_BPS)) / BPS;
        amountOut = _getAmountOut(inWithFee, qorReserve, usdReserve);
        if (amountOut == 0 || amountOut >= usdReserve) revert Slippage();
        if (amountOut < minOut) revert Slippage();
        qorReserve += effIn;
        usdReserve -= amountOut;
        // 0.1% fee leaves the pool as REAL QOR to the staking contract.
        if (stakeFee > 0) stake.notifyReward{value: stakeFee}(stakeFee);
        if (!qusd.transfer(to, amountOut)) revert TransferFailed();
        emit Swap(to, true, amountIn, amountOut, stakeFee);
    }

    function _swapUsdForQor(address to, uint256 amountIn, uint256 minOut) internal returns (uint256 amountOut) {
        if (qorReserve == 0 || usdReserve == 0) revert NoLiquidity();
        if (!qusd.transferFrom(msg.sender, address(this), amountIn)) revert TransferFailed();
        uint256 stakeFeeUsd = (amountIn * STAKE_FEE_BPS) / BPS;
        pendingUsdFees += stakeFeeUsd;
        uint256 effIn = amountIn - stakeFeeUsd;
        uint256 inWithFee = (effIn * (BPS - POOL_FEE_BPS)) / BPS;
        amountOut = _getAmountOut(inWithFee, usdReserve, qorReserve);
        if (amountOut == 0 || amountOut >= qorReserve) revert Slippage();
        if (amountOut < minOut) revert Slippage();
        usdReserve += effIn;
        qorReserve -= amountOut;
        (bool ok,) = payable(to).call{value: amountOut}("");
        if (!ok) revert TransferFailed();
        emit Swap(to, false, amountIn, amountOut, stakeFeeUsd);
    }

    /// Spot buy: QOR -> qUSD.
    function swapExactQorForUsd(uint256 minOut) external payable nonReentrant returns (uint256) {
        if (msg.value == 0) revert ZeroAmount();
        return _swapQorForUsd(msg.sender, msg.value, minOut);
    }

    /// Spot sell: qUSD -> QOR.
    function swapExactUsdForQor(uint256 amountIn, uint256 minOut) external nonReentrant returns (uint256) {
        if (amountIn == 0) revert ZeroAmount();
        return _swapUsdForQor(msg.sender, amountIn, minOut);
    }

    /// Convert accrued qUSD fees through the pool (fee-free, protocol's own
    /// conversion) and forward the resulting QOR to staking as real fees.
    function sweepUsdFeesToStake(uint256 minOut) external nonReentrant returns (uint256 qorOut) {
        uint256 amount = pendingUsdFees;
        if (amount == 0) revert ZeroAmount();
        if (qorReserve == 0 || usdReserve == 0) revert NoLiquidity();
        qorOut = (amount * qorReserve) / (usdReserve + amount);
        if (qorOut == 0 || qorOut >= qorReserve) revert Slippage();
        if (qorOut < minOut) revert Slippage();
        pendingUsdFees = 0;
        usdReserve += amount;
        qorReserve -= qorOut;
        stake.notifyReward{value: qorOut}(qorOut);
        emit UsdFeesSwept(amount, qorOut);
    }

    // ---- agent swaps (QorePay link caps + own daily tracker) ----

    function _checkAgentSwap(address buyer, address agent, uint256 qorSize) internal {
        (uint256 perTxCap, uint256 dailyCap,,, uint256 expiry, bool revoked) = qorePay.agentLinks(buyer, agent);
        if (perTxCap == 0 && dailyCap == 0) revert AgentNotLinked();
        if (revoked) revert AgentRevoked();
        if (block.timestamp > expiry) revert AgentExpired();
        if (qorSize > perTxCap) revert OverPerTxCap();
        uint256 today = block.timestamp / 1 days;
        DaySpend storage spend = agentDaySpend[buyer][agent];
        if (spend.dayId != today) {
            spend.dayId = today;
            spend.spent = 0;
        }
        if (spend.spent + qorSize > dailyCap) revert OverDailyCap();
        spend.spent += qorSize;
    }

    /// Agent swaps QOR -> qUSD for `buyer`, inside the buyer's link caps.
    function agentSwapQorForUsd(address buyer, uint256 minOut) external payable nonReentrant returns (uint256) {
        if (msg.value == 0) revert ZeroAmount();
        _checkAgentSwap(buyer, msg.sender, msg.value);
        return _swapQorForUsd(msg.sender, msg.value, minOut);
    }

    /// Agent swaps qUSD -> QOR for `buyer`. Cap size is the spot QOR value
    /// of the qUSD input at execution time.
    function agentSwapUsdForQor(address buyer, uint256 amountIn, uint256 minOut)
        external
        nonReentrant
        returns (uint256)
    {
        if (amountIn == 0) revert ZeroAmount();
        if (qorReserve == 0 || usdReserve == 0) revert NoLiquidity();
        uint256 qorSize = (amountIn * qorReserve) / usdReserve;
        _checkAgentSwap(buyer, msg.sender, qorSize);
        return _swapUsdForQor(msg.sender, amountIn, minOut);
    }
}
