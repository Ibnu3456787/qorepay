// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {QorePay} from "../src/QorePay.sol";
import {QoreUSD} from "../src/QoreUSD.sol";
import {QoreStake} from "../src/QoreStake.sol";
import {QoreSwap} from "../src/QoreSwap.sol";
import {MockPqc} from "./MockPqc.sol";

contract QoreSwapTest is Test {
    address constant PQC_VERIFY = 0x0000000000000000000000000000000000000a01;
    address constant PQC_KEYS = 0x0000000000000000000000000000000000000a02;

    QorePay pay;
    QoreUSD qusd;
    QoreStake stake;
    QoreSwap swap;

    address guardian = makeAddr("guardian");
    address merchant = makeAddr("merchant");
    address buyer = makeAddr("buyer");
    address agent = makeAddr("agent");
    address lp = makeAddr("lp");
    address trader = makeAddr("trader");
    address staker = makeAddr("staker");

    bytes32 constant CAT_GOODS = "goods";

    function setUp() public {
        MockPqc impl = new MockPqc();
        vm.etch(PQC_VERIFY, address(impl).code);
        vm.etch(PQC_KEYS, address(impl).code);
        vm.store(PQC_KEYS, bytes32(uint256(0)), bytes32(uint256(0x0101)));
        vm.store(PQC_KEYS, bytes32(uint256(1)), bytes32(hex"c0ffee0000000000000000000000000000000000000000000000000000000006"));
        pay = new QorePay(guardian);
        qusd = new QoreUSD();
        stake = new QoreStake();
        swap = new QoreSwap(address(qusd), address(pay), address(stake));
        stake.setFeeSource(address(swap), true);

        vm.deal(lp, 1000 ether);
        vm.deal(trader, 100 ether);
        vm.deal(buyer, 100 ether);
        vm.deal(agent, 100 ether);
        vm.deal(staker, 100 ether);

        qusd.mint(lp, 1_000_000 ether);
        qusd.mint(trader, 100_000 ether);
        qusd.mint(agent, 100_000 ether);

        vm.prank(merchant);
        pay.registerMerchant("Swap Shop");
        vm.prank(buyer);
        pay.deposit{value: 50 ether}();
        // Agent: 2 QOR per tx, 5 QOR per day.
        vm.prank(buyer);
        pay.linkAgent(agent, 2 ether, 5 ether, block.timestamp + 7 days, new bytes32[](0), new uint256[](0));

        // Seed the pool: 100 QOR + 10,000 qUSD (spot 100 qUSD/QOR).
        vm.startPrank(lp);
        qusd.approve(address(swap), type(uint256).max);
        swap.addLiquidity{value: 100 ether}(10_000 ether);
        vm.stopPrank();

        // A staker, so swap fees have somewhere real to go.
        vm.prank(staker);
        stake.stake{value: 10 ether}();
    }

    function test_firstLiquiditySetsReservesAndShares() public view {
        (uint256 qor, uint256 usd) = swap.getReserves();
        assertEq(qor, 100 ether);
        assertEq(usd, 10_000 ether);
        // sqrt(100e18 * 10000e18) = 1e21
        assertEq(swap.totalLp(), 1e21);
        assertEq(swap.lpBalance(lp), 1e21);
        assertEq(swap.spotPrice(), 100 ether);
    }

    function test_secondLiquidityRequiresRatio() public {
        vm.startPrank(trader);
        qusd.approve(address(swap), type(uint256).max);
        // 10 QOR needs 1,000 qUSD at current ratio; 500 is too little.
        vm.expectRevert(QoreSwap.InsufficientUsd.selector);
        swap.addLiquidity{value: 10 ether}(500 ether);
        uint256 shares = swap.addLiquidity{value: 10 ether}(1_000 ether);
        assertGt(shares, 0);
        (uint256 qor, uint256 usd) = swap.getReserves();
        assertEq(qor, 110 ether);
        assertEq(usd, 11_000 ether);
        vm.stopPrank();
    }

    function test_swapQorForUsdOutputAndFeeToStake() public {
        (uint256 expectedOut, uint256 expectedFee) = swap.quoteQorForUsd(1 ether);
        assertEq(expectedFee, 0.001 ether); // 0.1% of 1 QOR
        assertGt(expectedOut, 90 ether);
        assertLt(expectedOut, 100 ether);

        uint256 stakerPendingBefore = stake.pendingReward(staker);
        vm.prank(trader);
        uint256 out = swap.swapExactQorForUsd{value: 1 ether}(0);
        assertEq(out, expectedOut);
        assertEq(qusd.balanceOf(trader), 100_000 ether + expectedOut);
        // The 0.1% QOR fee reached the staker as real yield.
        assertEq(stake.pendingReward(staker) - stakerPendingBefore, 0.001 ether);
        (uint256 qor, uint256 usd) = swap.getReserves();
        assertEq(qor, 100 ether + 1 ether - 0.001 ether);
        assertEq(usd, 10_000 ether - expectedOut);
    }

    function test_swapUsdForQorAccruesUsdFees() public {
        vm.startPrank(trader);
        qusd.approve(address(swap), type(uint256).max);
        (uint256 expectedOut, uint256 expectedFee) = swap.quoteUsdForQor(100 ether);
        assertEq(expectedFee, 0.1 ether); // 0.1% of 100 qUSD
        uint256 qorBefore = trader.balance;
        uint256 out = swap.swapExactUsdForQor(100 ether, 0);
        assertEq(out, expectedOut);
        assertEq(trader.balance, qorBefore + expectedOut);
        // The qUSD fee is held in the contract, not in reserves.
        assertEq(swap.pendingUsdFees(), 0.1 ether);
        vm.stopPrank();
    }

    function test_sweepUsdFeesToStake() public {
        vm.startPrank(trader);
        qusd.approve(address(swap), type(uint256).max);
        swap.swapExactUsdForQor(100 ether, 0);
        vm.stopPrank();
        uint256 stakerBefore = stake.pendingReward(staker);
        uint256 qorOut = swap.sweepUsdFeesToStake(0);
        assertGt(qorOut, 0);
        assertEq(swap.pendingUsdFees(), 0);
        assertGt(stake.pendingReward(staker), stakerBefore);
        // Sweeping again with nothing accrued reverts.
        vm.expectRevert(QoreSwap.ZeroAmount.selector);
        swap.sweepUsdFeesToStake(0);
    }

    function test_swapSlippageProtection() public {
        vm.prank(trader);
        vm.expectRevert(QoreSwap.Slippage.selector);
        swap.swapExactQorForUsd{value: 1 ether}(10_000 ether); // impossible minOut
    }

    function test_removeLiquidityProportional() public {
        uint256 halfShares = swap.totalLp() / 2;
        uint256 qorBefore = lp.balance;
        uint256 usdBefore = qusd.balanceOf(lp);
        vm.prank(lp);
        (uint256 qorOut, uint256 usdOut) = swap.removeLiquidity(halfShares);
        assertEq(qorOut, 50 ether);
        assertEq(usdOut, 5_000 ether);
        assertEq(lp.balance, qorBefore + 50 ether);
        assertEq(qusd.balanceOf(lp), usdBefore + 5_000 ether);
        assertEq(swap.totalLp(), 1e21 - halfShares);
    }

    function test_lpTransfer() public {
        vm.prank(lp);
        swap.transferLp(trader, 1e20);
        assertEq(swap.lpBalance(trader), 1e20);
        assertEq(swap.lpBalance(lp), 1e21 - 1e20);
    }

    function test_agentSwapWithinCaps() public {
        vm.prank(agent);
        uint256 out = swap.agentSwapQorForUsd{value: 1 ether}(buyer, 0);
        assertGt(out, 0);
        (uint256 spent, uint256 dayId) = swap.agentDaySpend(buyer, agent);
        assertEq(spent, 1 ether);
        assertEq(dayId, block.timestamp / 1 days);
    }

    function test_agentSwapOverPerTxCapReverts() public {
        vm.prank(agent);
        vm.expectRevert(QoreSwap.OverPerTxCap.selector);
        swap.agentSwapQorForUsd{value: 3 ether}(buyer, 0);
    }

    function test_agentSwapDailyCapEnforcedAndResets() public {
        // 2 + 2 = 4 of 5 daily; a third 2 QOR swap exceeds it.
        vm.prank(agent);
        swap.agentSwapQorForUsd{value: 2 ether}(buyer, 0);
        vm.prank(agent);
        swap.agentSwapQorForUsd{value: 2 ether}(buyer, 0);
        vm.prank(agent);
        vm.expectRevert(QoreSwap.OverDailyCap.selector);
        swap.agentSwapQorForUsd{value: 2 ether}(buyer, 0);
        // Next day the tracker resets and the same swap works.
        vm.warp(block.timestamp + 1 days + 1);
        vm.prank(agent);
        uint256 out = swap.agentSwapQorForUsd{value: 2 ether}(buyer, 0);
        assertGt(out, 0);
    }

    function test_agentSwapRevokedReverts() public {
        vm.prank(buyer);
        pay.revokeAgent(agent);
        vm.prank(agent);
        vm.expectRevert(QoreSwap.AgentRevoked.selector);
        swap.agentSwapQorForUsd{value: 1 ether}(buyer, 0);
    }

    function test_agentSwapExpiredLinkReverts() public {
        vm.warp(block.timestamp + 8 days);
        vm.prank(agent);
        vm.expectRevert(QoreSwap.AgentExpired.selector);
        swap.agentSwapQorForUsd{value: 1 ether}(buyer, 0);
    }

    function test_agentSwapUsdForQorUsesSpotSize() public {
        // Spot is 100 qUSD/QOR, so 150 qUSD ~= 1.5 QOR: inside the 2 QOR cap.
        vm.startPrank(agent);
        qusd.approve(address(swap), type(uint256).max);
        uint256 out = swap.agentSwapUsdForQor(buyer, 150 ether, 0);
        assertGt(out, 0);
        // 300 qUSD ~= 3 QOR: over the 2 QOR per-tx cap.
        vm.expectRevert(QoreSwap.OverPerTxCap.selector);
        swap.agentSwapUsdForQor(buyer, 300 ether, 0);
        vm.stopPrank();
    }

    function test_agentSwapNotLinkedReverts() public {
        address stranger = makeAddr("stranger2");
        vm.deal(stranger, 10 ether);
        vm.prank(stranger);
        vm.expectRevert(QoreSwap.AgentNotLinked.selector);
        swap.agentSwapQorForUsd{value: 1 ether}(buyer, 0);
    }
}
