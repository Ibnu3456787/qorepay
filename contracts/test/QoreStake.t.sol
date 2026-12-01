// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {QoreStake} from "../src/QoreStake.sol";

contract QoreStakeTest is Test {
    QoreStake stake;
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address stranger = makeAddr("stranger");

    function setUp() public {
        stake = new QoreStake();
        vm.deal(alice, 100 ether);
        vm.deal(bob, 100 ether);
        vm.deal(stranger, 10 ether);
        // This test contract acts as the authorized fee source.
        stake.setFeeSource(address(this), true);
    }

    function test_stakeIncreasesBalance() public {
        vm.prank(alice);
        stake.stake{value: 10 ether}();
        assertEq(stake.staked(alice), 10 ether);
        assertEq(stake.totalStaked(), 10 ether);
        assertEq(address(stake).balance, 10 ether);
    }

    function test_stakeZeroReverts() public {
        vm.prank(alice);
        vm.expectRevert(QoreStake.ZeroAmount.selector);
        stake.stake{value: 0}();
    }

    function test_notifyRewardUnauthorizedReverts() public {
        vm.prank(stranger);
        vm.expectRevert(QoreStake.NotFeeSource.selector);
        stake.notifyReward{value: 1 ether}(1 ether);
    }

    function test_notifyRewardValueMismatchReverts() public {
        vm.expectRevert(QoreStake.ZeroAmount.selector);
        stake.notifyReward{value: 0.5 ether}(1 ether);
    }

    function test_noFeesNoRewards() public {
        vm.prank(alice);
        stake.stake{value: 10 ether}();
        assertEq(stake.pendingReward(alice), 0);
    }

    function test_proRataDistribution() public {
        vm.prank(alice);
        stake.stake{value: 10 ether}();
        vm.prank(bob);
        stake.stake{value: 30 ether}();
        // 4 QOR of real fees: alice 1/4, bob 3/4.
        stake.notifyReward{value: 4 ether}(4 ether);
        assertEq(stake.pendingReward(alice), 1 ether);
        assertEq(stake.pendingReward(bob), 3 ether);
    }

    function test_claimPaysRewards() public {
        vm.prank(alice);
        stake.stake{value: 10 ether}();
        stake.notifyReward{value: 2 ether}(2 ether);
        uint256 before = alice.balance;
        vm.prank(alice);
        stake.claim();
        assertEq(alice.balance, before + 2 ether);
        assertEq(stake.pendingReward(alice), 0);
        assertEq(stake.totalRewardsPaid(), 2 ether);
    }

    function test_unstakeReturnsStakePlusRewards() public {
        vm.prank(alice);
        stake.stake{value: 10 ether}();
        stake.notifyReward{value: 1 ether}(1 ether);
        uint256 before = alice.balance;
        vm.prank(alice);
        stake.unstake(4 ether);
        // 4 stake back + 1 reward.
        assertEq(alice.balance, before + 5 ether);
        assertEq(stake.staked(alice), 6 ether);
        assertEq(stake.totalStaked(), 6 ether);
    }

    function test_unstakeMoreThanStakedReverts() public {
        vm.prank(alice);
        stake.stake{value: 1 ether}();
        vm.prank(alice);
        vm.expectRevert(QoreStake.InsufficientStake.selector);
        stake.unstake(2 ether);
    }

    function test_multipleNotifiesAccumulate() public {
        vm.prank(alice);
        stake.stake{value: 10 ether}();
        stake.notifyReward{value: 1 ether}(1 ether);
        stake.notifyReward{value: 0.5 ether}(0.5 ether);
        assertEq(stake.pendingReward(alice), 1.5 ether);
        assertEq(stake.totalFeesReceived(), 1.5 ether);
    }

    function test_feesWithZeroStakersHeldThenDistributed() public {
        // Fees arrive before anyone stakes: held, not lost.
        stake.notifyReward{value: 2 ether}(2 ether);
        assertEq(stake.pendingRewards(), 2 ether);
        // First staker arrives; the held fees distribute on the NEXT notify.
        vm.prank(alice);
        stake.stake{value: 10 ether}();
        assertEq(stake.pendingReward(alice), 0);
        stake.notifyReward{value: 1 ether}(1 ether);
        // 2 held + 1 new = 3 QOR to the sole staker.
        assertEq(stake.pendingReward(alice), 3 ether);
        assertEq(stake.pendingRewards(), 0);
    }

    function test_lateStakerGetsNoPastRewards() public {
        vm.prank(alice);
        stake.stake{value: 10 ether}();
        stake.notifyReward{value: 2 ether}(2 ether);
        vm.prank(alice);
        stake.claim();
        // Bob stakes AFTER the distribution: no share of the past 2 QOR.
        vm.prank(bob);
        stake.stake{value: 10 ether}();
        assertEq(stake.pendingReward(bob), 0);
        stake.notifyReward{value: 2 ether}(2 ether);
        // Now split 50/50 on the new 2 QOR.
        assertEq(stake.pendingReward(alice), 1 ether);
        assertEq(stake.pendingReward(bob), 1 ether);
    }

    function test_directTransferReverts() public {
        vm.prank(alice);
        (bool ok,) = address(stake).call{value: 1 ether}("");
        assertFalse(ok);
    }

    function test_setFeeSourceOnlyOwner() public {
        vm.prank(stranger);
        vm.expectRevert(QoreStake.NotOwner.selector);
        stake.setFeeSource(stranger, true);
    }
}
