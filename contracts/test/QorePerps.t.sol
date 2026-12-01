// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {QorePay} from "../src/QorePay.sol";
import {QoreStake} from "../src/QoreStake.sol";
import {QoreOracle} from "../src/QoreOracle.sol";
import {QorePerps} from "../src/QorePerps.sol";
import {MockPqc} from "./MockPqc.sol";

contract QorePerpsTest is Test {
    address constant PQC_VERIFY = 0x0000000000000000000000000000000000000a01;
    address constant PQC_KEYS = 0x0000000000000000000000000000000000000a02;

    QorePay pay;
    QoreStake stake;
    QoreOracle oracle;
    QorePerps perps;

    address guardian = makeAddr("guardian");
    address buyer = makeAddr("buyer");
    address agent = makeAddr("agent");
    address trader = makeAddr("trader");
    address trader2 = makeAddr("trader2");
    address liquidator = makeAddr("liquidator");
    address staker = makeAddr("staker");

    // 1 QOR margin at 10x: margin = 1e18*1000/1010, notional = margin*10.
    uint256 constant MARGIN_1_10X = 990099009900990099;
    uint256 constant NOTIONAL_1_10X = 9900990099009900990;
    uint256 constant OPEN_FEE_1_10X = 9900990099009901;
    uint256 constant CLOSE_FEE_1_10X = 9900990099009900;

    function setUp() public {
        MockPqc impl = new MockPqc();
        vm.etch(PQC_VERIFY, address(impl).code);
        vm.etch(PQC_KEYS, address(impl).code);
        vm.store(PQC_KEYS, bytes32(uint256(0)), bytes32(uint256(0x0101)));
        vm.store(PQC_KEYS, bytes32(uint256(1)), bytes32(hex"c0ffee0000000000000000000000000000000000000000000000000000000006"));
        pay = new QorePay(guardian);
        stake = new QoreStake();
        oracle = new QoreOracle(100 ether); // $100 per QOR
        perps = new QorePerps(address(oracle), address(pay), address(stake));
        stake.setFeeSource(address(perps), true);

        vm.deal(trader, 100 ether);
        vm.deal(trader2, 100 ether);
        vm.deal(liquidator, 10 ether);
        vm.deal(agent, 100 ether);
        vm.deal(buyer, 100 ether);
        vm.deal(staker, 100 ether);

        vm.prank(buyer);
        pay.linkAgent(agent, 2 ether, 3 ether, block.timestamp + 7 days, new bytes32[](0), new uint256[](0));

        // House pool: 100 QOR of counterparty capital.
        perps.fundPool{value: 100 ether}();
        // A staker, so perps fees have somewhere real to go.
        vm.prank(staker);
        stake.stake{value: 10 ether}();
    }

    function _openLong(address who, uint256 marginValue, uint256 lev) internal returns (uint256 id) {
        vm.prank(who);
        id = perps.openPosition{value: marginValue}(true, lev, 0);
    }

    function _openShort(address who, uint256 marginValue, uint256 lev) internal returns (uint256 id) {
        vm.prank(who);
        id = perps.openPosition{value: marginValue}(false, lev, 0);
    }

    function test_oracleSetPrice() public {
        assertEq(oracle.getPrice(), 100 ether);
        oracle.setPrice(120 ether);
        assertEq(oracle.getPrice(), 120 ether);
        assertEq(perps.markPrice(), 120 ether);
        vm.prank(trader);
        vm.expectRevert(QoreOracle.NotOwner.selector);
        oracle.setPrice(1 ether);
    }

    function test_openLongFieldsAndOpenFeeToStake() public {
        uint256 id = _openLong(trader, 1 ether, 10);
        (uint256 pid, address t, bool isLong, uint256 lev, uint256 margin, uint256 entry, uint256 notional, uint256 expiry, , bool closed) =
            perps.positions(id);
        assertEq(pid, id);
        assertEq(t, trader);
        assertTrue(isLong);
        assertEq(lev, 10);
        assertEq(margin, MARGIN_1_10X);
        assertEq(entry, 100 ether);
        assertEq(notional, NOTIONAL_1_10X);
        assertEq(expiry, 0);
        assertFalse(closed);
        assertEq(perps.longOpenInterest(), NOTIONAL_1_10X);
        assertEq(perps.totalLockedMargin(), MARGIN_1_10X);
        // The 0.1% open fee reached the staker as real yield (minus 1 wei
        // of accRewardPerShare rounding dust, which stays in the contract).
        assertEq(stake.pendingReward(staker), OPEN_FEE_1_10X - 1);
    }

    function test_openShort() public {
        uint256 id = _openShort(trader, 1 ether, 10);
        (,, bool isLong,,,, uint256 notional,,,) = perps.positions(id);
        assertFalse(isLong);
        assertEq(notional, NOTIONAL_1_10X);
        assertEq(perps.shortOpenInterest(), NOTIONAL_1_10X);
    }

    function test_closeLongProfitBalancedOi() public {
        // Balanced OI (one long + one short) => zero funding on close.
        uint256 longId = _openLong(trader, 1 ether, 10);
        _openShort(trader2, 1 ether, 10);
        oracle.setPrice(110 ether); // +10%
        uint256 before = trader.balance;
        vm.prank(trader);
        perps.closePosition(longId);
        // payout = margin + pnl - closeFee
        //   = 990099009900990099 + 990099009900990099 - 9900990099009900
        uint256 expected = 1_970_297_029_702_970_298;
        assertApproxEqAbs(trader.balance - before, expected, 1e12);
        (,,,,,,,,, bool closed) = perps.positions(longId);
        assertTrue(closed);
        assertEq(perps.longOpenInterest(), 0);
    }

    function test_closeShortProfit() public {
        uint256 longId = _openLong(trader2, 1 ether, 10);
        uint256 shortId = _openShort(trader, 1 ether, 10);
        oracle.setPrice(90 ether); // -10%: short wins
        uint256 before = trader.balance;
        vm.prank(trader);
        perps.closePosition(shortId);
        uint256 expected = 1_970_297_029_702_970_298;
        assertApproxEqAbs(trader.balance - before, expected, 1e12);
        (,,,,,,,,, bool closedLong) = perps.positions(longId);
        assertFalse(closedLong); // the long is still open
    }

    function test_closeLongLoss() public {
        uint256 longId = _openLong(trader, 1 ether, 10);
        _openShort(trader2, 1 ether, 10); // balance OI => no funding
        oracle.setPrice(95 ether); // -5%
        uint256 before = trader.balance;
        vm.prank(trader);
        perps.closePosition(longId);
        // payout = margin + pnl - closeFee
        //   = 990099009900990099 - 495049504950495049 - 9900990099009900
        uint256 expected = 485_148_514_851_485_150;
        assertApproxEqAbs(trader.balance - before, expected, 1e12);
    }

    function test_fundingChargedToMajoritySide() public {
        // Only a long is open: skew is +10000 bps, funding = 1% of notional.
        uint256 longId = _openLong(trader, 1 ether, 10);
        assertEq(perps.fundingFee(longId), NOTIONAL_1_10X / 100); // 0.099... QOR
        oracle.setPrice(110 ether);
        uint256 before = trader.balance;
        vm.prank(trader);
        perps.closePosition(longId);
        // payout = margin + pnl - closeFee - funding
        uint256 expected = 1_871_287_128_712_871_289;
        assertApproxEqAbs(trader.balance - before, expected, 1e12);
    }

    function test_fundingZeroForMinoritySide() public {
        uint256 longId = _openLong(trader, 1 ether, 10);
        _openLong(trader2, 1 ether, 10);
        uint256 shortId = _openShort(trader, 1 ether, 10);
        // Longs dominate 2:1, so the short is the minority: no funding.
        assertEq(perps.fundingFee(shortId), 0);
        assertGt(perps.fundingFee(longId), 0);
    }

    function test_liquidationPaysLiquidatorFivePercent() public {
        uint256 longId = _openLong(trader, 1 ether, 10);
        oracle.setPrice(90.5 ether); // -9.5%: equity ~0.0495, maintenance ~0.099
        (int256 equity, uint256 maintenance, bool liquidatable) = perps.positionEquity(longId);
        assertTrue(liquidatable);
        assertLt(equity, int256(maintenance));
        uint256 liqBefore = liquidator.balance;
        uint256 traderBefore = trader.balance;
        vm.prank(liquidator);
        perps.liquidate(longId);
        // equity = 49504950495049505; reward 5% = 2475247524752475; trader keeps the rest.
        assertApproxEqAbs(liquidator.balance - liqBefore, 2_475_247_524_752_475, 1e12);
        assertApproxEqAbs(trader.balance - traderBefore, 47_029_702_970_297_030, 1e12);
        (,,,,,,,,, bool closed) = perps.positions(longId);
        assertTrue(closed);
    }

    function test_liquidationNotPossibleWhenHealthy() public {
        uint256 longId = _openLong(trader, 1 ether, 10);
        oracle.setPrice(99 ether); // -1%: equity ~0.89, far above maintenance
        (, , bool liquidatable) = perps.positionEquity(longId);
        assertFalse(liquidatable);
        vm.prank(liquidator);
        vm.expectRevert(QorePerps.NotLiquidatable.selector);
        perps.liquidate(longId);
    }

    function test_datedFutureSettleAfterExpiry() public {
        vm.prank(trader);
        uint256 id = perps.openPosition{value: 1 ether}(true, 10, block.timestamp + 1 days);
        // Closing before expiry works normally.
        vm.prank(trader);
        perps.closePosition(id);
        // Second future: let it expire, then close must redirect to settle.
        vm.prank(trader);
        uint256 id2 = perps.openPosition{value: 1 ether}(true, 10, block.timestamp + 1 days);
        vm.warp(block.timestamp + 2 days);
        vm.prank(trader);
        vm.expectRevert(QorePerps.ExpiredUseSettle.selector);
        perps.closePosition(id2);
        oracle.setPrice(105 ether);
        uint256 before = trader.balance;
        vm.prank(liquidator); // anyone may settle
        perps.settleExpired(id2);
        assertGt(trader.balance, before);
        (,,,,,,,,, bool closed) = perps.positions(id2);
        assertTrue(closed);
    }

    function test_settleExpiredTooEarlyReverts() public {
        vm.prank(trader);
        uint256 id = perps.openPosition{value: 1 ether}(true, 10, block.timestamp + 1 days);
        vm.expectRevert(QorePerps.NotExpired.selector);
        perps.settleExpired(id);
    }

    function test_closeOnlyTrader() public {
        uint256 id = _openLong(trader, 1 ether, 10);
        vm.prank(trader2);
        vm.expectRevert(QorePerps.NotTrader.selector);
        perps.closePosition(id);
    }

    function test_leverageBounds() public {
        vm.prank(trader);
        vm.expectRevert(QorePerps.BadLeverage.selector);
        perps.openPosition{value: 1 ether}(true, 0, 0);
        vm.prank(trader);
        vm.expectRevert(QorePerps.BadLeverage.selector);
        perps.openPosition{value: 1 ether}(true, 101, 0);
        // 100x itself is allowed (math verified safe in the header note).
        vm.prank(trader);
        uint256 id = perps.openPosition{value: 1 ether}(true, 100, 0);
        (,,, uint256 lev,,,,,,) = perps.positions(id);
        assertEq(lev, 100);
    }

    function test_insufficientPoolRevertsFailClosed() public {
        // 50 QOR at 100x, price doubles: the win (~4,590 QOR) dwarfs the
        // 100 QOR house pool, so the close must revert, not pay thin air.
        vm.prank(trader);
        uint256 id = perps.openPosition{value: 50 ether}(true, 100, 0);
        oracle.setPrice(200 ether);
        vm.prank(trader);
        vm.expectRevert("insufficient pool");
        perps.closePosition(id);
    }

    function test_agentOpenWithinCaps() public {
        vm.prank(agent);
        uint256 id = perps.openPositionForAgent{value: 1 ether}(buyer, true, 10, 0);
        (uint256 spent, uint256 dayId) = perps.agentDaySpend(buyer, agent);
        assertEq(spent, 1 ether);
        assertEq(dayId, block.timestamp / 1 days);
        (, address t,,,,,,,,) = perps.positions(id);
        assertEq(t, agent);
    }

    function test_agentOpenOverPerTxCapReverts() public {
        vm.prank(agent);
        vm.expectRevert(QorePerps.OverPerTxCap.selector);
        perps.openPositionForAgent{value: 2.5 ether}(buyer, true, 10, 0);
    }

    function test_agentOpenDailyCapEnforced() public {
        vm.prank(agent);
        perps.openPositionForAgent{value: 1 ether}(buyer, true, 10, 0);
        vm.prank(agent);
        perps.openPositionForAgent{value: 1 ether}(buyer, true, 10, 0);
        // 2 spent of 3 daily; another 1.5 exceeds it.
        vm.prank(agent);
        vm.expectRevert(QorePerps.OverDailyCap.selector);
        perps.openPositionForAgent{value: 1.5 ether}(buyer, true, 10, 0);
    }

    function test_agentOpenRevokedReverts() public {
        vm.prank(buyer);
        pay.revokeAgent(agent);
        vm.prank(agent);
        vm.expectRevert(QorePerps.AgentRevoked.selector);
        perps.openPositionForAgent{value: 1 ether}(buyer, true, 10, 0);
    }
}
