// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title QoreStake
/// @notice Stake native QOR and earn yield funded ONLY by real protocol fees.
///
/// HONEST-YIELD NOTE (read this first):
/// - Rewards come exclusively from actual fees sent here via
///   `notifyReward` by authorized protocol contracts (QoreSwap's 0.1% swap
///   fee share and QorePerps' open/close fees). Every reward wei is QOR
///   that somebody really paid as a fee and that this contract really holds.
/// - No trading / no fees  =>  no rewards. Nothing is printed from nothing:
///   there is no inflation, no minting, no emission schedule.
/// - Rewards accrue pro-rata per staked share (accRewardPerShare pattern,
///   scaled by 1e18). Rounding dust (sub-wei per share) stays in the
///   contract and is folded into the next distribution.
/// - Fees that arrive while nobody is staked are held as `pendingRewards`
///   and folded into the next distribution once staking exists, so early
///   fees are never lost or pocketed.
///
/// Testnet only (QoreChain diana, chain 9800). No mainnet, no real funds.
contract QoreStake {
    uint256 public constant ACC_PRECISION = 1e18;

    address public immutable owner;

    /// Contracts allowed to push real fees in (QoreSwap, QorePerps, ...).
    mapping(address => bool) public feeSources;

    uint256 public totalStaked;
    /// Accumulated rewards per 1 staked wei, scaled by ACC_PRECISION.
    uint256 public accRewardPerShare;
    /// Fees received while totalStaked == 0, awaiting the next distribution.
    uint256 public pendingRewards;
    uint256 public totalRewardsPaid;
    uint256 public totalFeesReceived;

    mapping(address => uint256) public staked;
    mapping(address => uint256) public rewardDebt;

    event FeeSourceSet(address indexed source, bool allowed);
    event Staked(address indexed user, uint256 amount);
    event Unstaked(address indexed user, uint256 amount);
    event RewardClaimed(address indexed user, uint256 amount);
    event RewardNotified(address indexed source, uint256 amount);

    error NotOwner();
    error NotFeeSource();
    error ZeroAmount();
    error InsufficientStake();
    error TransferFailed();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    bool private locked;
    modifier nonReentrant() {
        require(!locked, "reentrant");
        locked = true;
        _;
        locked = false;
    }

    constructor() {
        owner = msg.sender;
    }

    /// Owner whitelists a protocol contract as a fee source.
    function setFeeSource(address source, bool allowed) external onlyOwner {
        feeSources[source] = allowed;
        emit FeeSourceSet(source, allowed);
    }

    /// An authorized protocol contract pushes REAL fee QOR it collected.
    /// `msg.value` must equal `amount`; the value is distributed to stakers.
    function notifyReward(uint256 amount) external payable {
        if (!feeSources[msg.sender]) revert NotFeeSource();
        if (msg.value != amount || amount == 0) revert ZeroAmount();
        totalFeesReceived += amount;
        if (totalStaked == 0) {
            // Nobody to pay yet: hold it, distribute on the next notify
            // once staking exists.
            pendingRewards += amount;
        } else {
            uint256 total = amount + pendingRewards;
            pendingRewards = 0;
            accRewardPerShare += (total * ACC_PRECISION) / totalStaked;
        }
        emit RewardNotified(msg.sender, amount);
    }

    function pendingReward(address user) public view returns (uint256) {
        return (staked[user] * accRewardPerShare) / ACC_PRECISION - rewardDebt[user];
    }

    /// Pays out the caller's accrued rewards and refreshes their debt.
    /// Debt is updated BEFORE the external call (checks-effects-interactions).
    function _harvest(address user) internal {
        uint256 pending = pendingReward(user);
        rewardDebt[user] = (staked[user] * accRewardPerShare) / ACC_PRECISION;
        if (pending > 0) {
            totalRewardsPaid += pending;
            (bool ok,) = payable(user).call{value: pending}("");
            if (!ok) revert TransferFailed();
            emit RewardClaimed(user, pending);
        }
    }

    function stake() external payable nonReentrant {
        if (msg.value == 0) revert ZeroAmount();
        _harvest(msg.sender);
        staked[msg.sender] += msg.value;
        totalStaked += msg.value;
        rewardDebt[msg.sender] = (staked[msg.sender] * accRewardPerShare) / ACC_PRECISION;
        emit Staked(msg.sender, msg.value);
    }

    function unstake(uint256 amount) external nonReentrant {
        if (amount == 0) revert ZeroAmount();
        if (staked[msg.sender] < amount) revert InsufficientStake();
        _harvest(msg.sender);
        staked[msg.sender] -= amount;
        totalStaked -= amount;
        rewardDebt[msg.sender] = (staked[msg.sender] * accRewardPerShare) / ACC_PRECISION;
        (bool ok,) = payable(msg.sender).call{value: amount}("");
        if (!ok) revert TransferFailed();
        emit Unstaked(msg.sender, amount);
    }

    function claim() external nonReentrant {
        _harvest(msg.sender);
    }

    /// Direct QOR transfers are rejected so funds cannot get stuck here
    /// outside the stake / fee accounting.
    receive() external payable {
        revert("use stake() or notifyReward()");
    }
}
