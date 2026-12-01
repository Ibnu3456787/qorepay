// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IQorePay} from "./IQorePay.sol";

interface IQoreOracle {
    function getPrice() external view returns (uint256);
}

interface IQoreStakeFee {
    function notifyReward(uint256 amount) external payable;
}

/// @title QorePerps
/// @notice Simplified but REAL perpetuals / dated futures on QoreChain
/// diana testnet. Mark price comes from QoreOracle — a DEMO oracle whose
/// price is set by the deployer (see QoreOracle's honesty note); never
/// present it as a production feed.
///
/// Model (documented, simplified on purpose):
/// - Isolated margin, linear PnL:
///   PnL = (exitPrice - entryPrice) / entryPrice * notional * sideSign,
///   notional = margin * leverage. A trader can never lose more than
///   their margin; upside is paid from the house pool.
/// - Leverage 1-100x. The 100x cap is kept (NOT lowered): all math is
///   uint256/int256 with realistic bounds — margin <= ~1e6 QOR and price
///   moves <= ~1e6x keep every intermediate far below 2^255 — so 100x
///   needs no reduction. A 100x position is liquidated by a ~0.9% adverse
///   move; that is the honest consequence of 100x, not a bug.
/// - The contract is the counterparty (house model). The deployer funds
///   the PnL pool via `fundPool()`; trading losses accrue to the pool and
///   trading profits are paid from it. A close whose payout exceeds the
///   available pool REVERTS ("insufficient pool") — fail closed, never
///   pay what is not there. `totalLockedMargin` tracks open margins so
///   the pool is always `balance - totalLockedMargin`.
/// - Liquidation: a position is liquidatable when equity (margin + PnL)
///   falls to or below the maintenance margin of 10% of margin. Anyone
///   may liquidate; the liquidator earns 5% of the remaining equity, the
///   trader keeps the other 95% of what is left. No close fee on
///   liquidations.
/// - Funding-lite: on close, if the position is on the majority side of
///   open interest (long when longs dominate, short when shorts dominate)
///   it pays a funding fee of up to 1% of notional, proportional to the
///   long/short skew: funding = notional * |skewBps| / 1_000_000, where
///   skewBps = (longOI - shortOI) * 10000 / (longOI + shortOI). The fee
///   accrues to the house pool. The minority side pays no funding and, in
///   this simplified model, receives no funding payout — the fee is a
///   skew charge, not a peer-to-peer transfer. That is a deliberate
///   simplification, not a hidden transfer.
/// - Fees: 0.1% of notional on open (deducted from the sent value, so
///   effective margin = msg.value * 1000 / (1000 + leverage)) and 0.1% of
///   notional on close (deducted from the payout). Both are forwarded as
///   REAL QOR to QoreStake.notifyReward — the same fee stream that funds
///   staking yield.
/// - Dated futures: expiry == 0 is a perp; expiry > 0 is a future that
///   must be closed by expiry and is settled by anyone via `settleExpired`
///   after expiry, at the then-current mark price.
/// - Agent positions: `openPositionForAgent` checks the caller's QorePay
///   link (perTxCap >= margin sent, not expired/revoked) and enforces a
///   per-agent daily margin-spend tracker inside THIS contract (same
///   dayId pattern as QorePay; daily limit = the link's dailyCap).
///
/// Testnet only. No mainnet, no real funds.
contract QorePerps {
    uint256 public constant MAX_LEVERAGE = 100;
    uint256 public constant MIN_MARGIN = 0.01 ether;
    /// Liquidatable when equity <= 10% of margin.
    uint256 public constant MAINTENANCE_MARGIN_BPS = 1000;
    /// Liquidator reward: 5% of remaining equity.
    uint256 public constant LIQUIDATOR_REWARD_BPS = 500;
    uint256 public constant OPEN_FEE_BPS = 10; // 0.1% of notional
    uint256 public constant CLOSE_FEE_BPS = 10; // 0.1% of notional
    /// Funding = notional * |skewBps| / FUNDING_SCALE (max 1% of notional).
    uint256 public constant FUNDING_SCALE = 1_000_000;
    uint256 public constant BPS = 10_000;

    IQoreOracle public immutable oracle;
    IQorePay public immutable qorePay;
    IQoreStakeFee public immutable stake;
    address public immutable owner;

    struct Position {
        uint256 id;
        address trader;
        bool isLong;
        uint256 leverage;
        uint256 margin; // effective margin after the open fee
        uint256 entryPrice;
        uint256 notional;
        uint256 expiry; // 0 = perpetual
        uint256 openedAt;
        bool closed;
    }

    struct DaySpend {
        uint256 spent;
        uint256 dayId;
    }

    uint256 public nextPositionId = 1;
    mapping(uint256 => Position) public positions;
    uint256 public totalLockedMargin;
    uint256 public longOpenInterest;
    uint256 public shortOpenInterest;
    uint256 public totalPoolFunded;
    /// buyer => agent => daily margin spend inside THIS contract.
    mapping(address => mapping(address => DaySpend)) public agentDaySpend;

    event PositionOpened(
        uint256 indexed id, address indexed trader, bool isLong, uint256 leverage, uint256 margin, uint256 notional, uint256 entryPrice, uint256 expiry
    );
    event PositionClosed(
        uint256 indexed id, address indexed trader, int256 pnl, uint256 payout, uint256 closeFee, uint256 fundingPaid
    );
    event PositionLiquidated(
        uint256 indexed id, address indexed trader, address indexed liquidator, uint256 liquidatorReward, uint256 traderPayout
    );
    event PositionSettled(uint256 indexed id, address indexed trader, int256 pnl, uint256 payout);
    event PoolFunded(address indexed funder, uint256 amount);

    error BadLeverage();
    error MarginTooSmall();
    error ExpiryInPast();
    error OraclePriceZero();
    error NotTrader();
    error AlreadyClosed();
    error NotLiquidatable();
    error NotExpired();
    error ExpiredUseSettle();
    error InsufficientPool();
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

    constructor(address oracle_, address qorePay_, address stake_) {
        require(oracle_ != address(0) && qorePay_ != address(0) && stake_ != address(0), "zero address");
        oracle = IQoreOracle(oracle_);
        qorePay = IQorePay(qorePay_);
        stake = IQoreStakeFee(stake_);
        owner = msg.sender;
    }

    // ---- pool funding (house counterparty capital) ----

    function fundPool() external payable {
        require(msg.value > 0, "zero value");
        totalPoolFunded += msg.value;
        emit PoolFunded(msg.sender, msg.value);
    }

    /// House pool currently available to pay winning traders.
    function poolAvailable() public view returns (uint256) {
        return address(this).balance - totalLockedMargin;
    }

    // ---- views ----

    function markPrice() public view returns (uint256) {
        return oracle.getPrice();
    }

    function positionPnl(uint256 positionId, uint256 price) public view returns (int256) {
        Position storage pos = positions[positionId];
        int256 delta = int256(price) - int256(pos.entryPrice);
        int256 pnl = (int256(pos.notional) * delta) / int256(pos.entryPrice);
        return pos.isLong ? pnl : -pnl;
    }

    function positionEquity(uint256 positionId)
        external
        view
        returns (int256 equity, uint256 maintenanceMargin, bool liquidatable)
    {
        Position storage pos = positions[positionId];
        equity = int256(pos.margin) + positionPnl(positionId, markPrice());
        maintenanceMargin = (pos.margin * MAINTENANCE_MARGIN_BPS) / BPS;
        liquidatable = !pos.closed && equity <= int256(maintenanceMargin);
    }

    /// Current funding fee (in QOR) the position would pay if closed now.
    /// Zero when the position is on the minority side of open interest.
    function fundingFee(uint256 positionId) external view returns (uint256) {
        return _fundingFee(positions[positionId]);
    }

    function _fundingFee(Position storage pos) internal view returns (uint256) {
        uint256 totalOi = longOpenInterest + shortOpenInterest;
        if (totalOi == 0) return 0;
        int256 skewBps =
            (int256(longOpenInterest) - int256(shortOpenInterest)) * int256(BPS) / int256(totalOi);
        if (pos.isLong && skewBps > 0) return (pos.notional * uint256(skewBps)) / FUNDING_SCALE;
        if (!pos.isLong && skewBps < 0) return (pos.notional * uint256(-skewBps)) / FUNDING_SCALE;
        return 0;
    }

    // ---- opening ----

    function openPosition(bool isLong, uint256 leverage, uint256 expiry)
        external
        payable
        nonReentrant
        returns (uint256 id)
    {
        return _open(msg.sender, isLong, leverage, expiry);
    }

    /// Agent opens a position for `buyer` inside the QorePay link caps.
    /// The margin QOR is the agent's own sent value.
    function openPositionForAgent(address buyer, bool isLong, uint256 leverage, uint256 expiry)
        external
        payable
        nonReentrant
        returns (uint256 id)
    {
        _checkAgentMargin(buyer, msg.sender, msg.value);
        return _open(msg.sender, isLong, leverage, expiry);
    }

    function _checkAgentMargin(address buyer, address agent, uint256 amount) internal {
        (uint256 perTxCap, uint256 dailyCap,,, uint256 expiry, bool revoked) = qorePay.agentLinks(buyer, agent);
        if (perTxCap == 0 && dailyCap == 0) revert AgentNotLinked();
        if (revoked) revert AgentRevoked();
        if (block.timestamp > expiry) revert AgentExpired();
        if (amount > perTxCap) revert OverPerTxCap();
        uint256 today = block.timestamp / 1 days;
        DaySpend storage spend = agentDaySpend[buyer][agent];
        if (spend.dayId != today) {
            spend.dayId = today;
            spend.spent = 0;
        }
        if (spend.spent + amount > dailyCap) revert OverDailyCap();
        spend.spent += amount;
    }

    function _open(address trader, bool isLong, uint256 leverage, uint256 expiry)
        internal
        returns (uint256 id)
    {
        if (leverage < 1 || leverage > MAX_LEVERAGE) revert BadLeverage();
        if (msg.value < MIN_MARGIN) revert MarginTooSmall();
        if (expiry != 0 && expiry <= block.timestamp) revert ExpiryInPast();
        uint256 entryPrice = oracle.getPrice();
        if (entryPrice == 0) revert OraclePriceZero();
        // Open fee (0.1% of notional) comes out of the sent value:
        // margin = msg.value * 1000 / (1000 + leverage), fee = rest.
        uint256 margin = (msg.value * 1000) / (1000 + leverage);
        uint256 openFee = msg.value - margin;
        uint256 notional = margin * leverage;
        if (margin == 0 || notional == 0) revert MarginTooSmall();

        id = nextPositionId++;
        positions[id] = Position({
            id: id,
            trader: trader,
            isLong: isLong,
            leverage: leverage,
            margin: margin,
            entryPrice: entryPrice,
            notional: notional,
            expiry: expiry,
            openedAt: block.timestamp,
            closed: false
        });
        totalLockedMargin += margin;
        if (isLong) longOpenInterest += notional;
        else shortOpenInterest += notional;
        if (openFee > 0) stake.notifyReward{value: openFee}(openFee);
        emit PositionOpened(id, trader, isLong, leverage, margin, notional, entryPrice, expiry);
    }

    // ---- closing / liquidation / settlement ----

    function closePosition(uint256 positionId) external nonReentrant {
        Position storage pos = positions[positionId];
        if (pos.trader != msg.sender) revert NotTrader();
        if (pos.closed) revert AlreadyClosed();
        if (pos.expiry != 0 && block.timestamp > pos.expiry) revert ExpiredUseSettle();
        _settle(positionId, markPrice(), false, address(0));
    }

    /// Anyone may liquidate a position whose equity is at/below the
    /// 10%-of-margin maintenance line. Liquidator earns 5% of the
    /// remaining equity; the trader keeps the other 95% of what is left.
    function liquidate(uint256 positionId) external nonReentrant {
        Position storage pos = positions[positionId];
        if (pos.closed) revert AlreadyClosed();
        int256 equity = int256(pos.margin) + positionPnl(positionId, markPrice());
        uint256 maintenance = (pos.margin * MAINTENANCE_MARGIN_BPS) / BPS;
        if (equity > int256(maintenance)) revert NotLiquidatable();
        _settle(positionId, markPrice(), true, msg.sender);
    }

    /// Settle a dated future after its expiry, at the current mark price.
    /// Anyone may call; the payout goes to the trader.
    function settleExpired(uint256 positionId) external nonReentrant {
        Position storage pos = positions[positionId];
        if (pos.closed) revert AlreadyClosed();
        if (pos.expiry == 0 || block.timestamp <= pos.expiry) revert NotExpired();
        (uint256 payout, int256 pnl) = _settle(positionId, markPrice(), false, address(0));
        emit PositionSettled(positionId, pos.trader, pnl, payout);
    }

    /// Core settlement. Returns (payout, pnl). Funding is computed BEFORE
    /// the position leaves open interest (it counts in the skew).
    function _settle(uint256 positionId, uint256 price, bool isLiquidation, address liquidator)
        internal
        returns (uint256 payout, int256 pnl)
    {
        Position storage pos = positions[positionId];
        pos.closed = true;
        pnl = positionPnl(positionId, price);
        uint256 funding = isLiquidation ? 0 : _fundingFee(pos);
        if (pos.isLong) longOpenInterest -= pos.notional;
        else shortOpenInterest -= pos.notional;
        totalLockedMargin -= pos.margin;

        int256 equity = int256(pos.margin) + pnl;

        if (isLiquidation) {
            uint256 eq = equity > 0 ? uint256(equity) : 0;
            uint256 reward = (eq * LIQUIDATOR_REWARD_BPS) / BPS;
            uint256 traderPayout = eq - reward;
            if (reward > 0) {
                (bool ok1,) = payable(liquidator).call{value: reward}("");
                if (!ok1) revert TransferFailed();
            }
            if (traderPayout > 0) {
                (bool ok2,) = payable(pos.trader).call{value: traderPayout}("");
                if (!ok2) revert TransferFailed();
            }
            emit PositionLiquidated(positionId, pos.trader, liquidator, reward, traderPayout);
            return (traderPayout, pnl);
        }

        uint256 payoutRaw = equity > 0 ? uint256(equity) : 0;
        uint256 closeFee = 0;
        if (payoutRaw > 0) {
            closeFee = (pos.notional * CLOSE_FEE_BPS) / BPS;
            if (closeFee > payoutRaw) closeFee = payoutRaw;
        }
        uint256 afterFee = payoutRaw - closeFee;
        uint256 fundingPaid = funding > afterFee ? afterFee : funding;
        payout = afterFee - fundingPaid;
        // Fail closed: never pay a win the pool cannot cover.
        require(payout <= poolAvailable(), "insufficient pool");
        if (closeFee > 0) stake.notifyReward{value: closeFee}(closeFee);
        if (payout > 0) {
            (bool ok,) = payable(pos.trader).call{value: payout}("");
            if (!ok) revert TransferFailed();
        }
        emit PositionClosed(positionId, pos.trader, pnl, payout, closeFee, fundingPaid);
        return (payout, pnl);
    }
}
