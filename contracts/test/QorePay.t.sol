// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {QorePay} from "../src/QorePay.sol";

/// Stand-in for the QoreChain precompiles on Foundry's local EVM.
/// A signature counts as valid when it equals keccak256("ok", key, message).
contract MockPqc {
    bool public registered = true;
    bool public proven = true;
    bytes public key = hex"c0ffee";

    function set(bool registered_, bool proven_) external {
        registered = registered_;
        proven = proven_;
    }

    function pqcVerify(bytes calldata pubkey, bytes calldata signature, bytes calldata message)
        external
        pure
        returns (bool)
    {
        return keccak256(signature)
            == keccak256(abi.encodePacked(keccak256(abi.encodePacked("ok", pubkey, message))));
    }

    function pqcKeyStatus(address) external view returns (bool, uint8, bytes memory, bool) {
        return (registered, 1, registered ? key : bytes(""), proven);
    }
}

contract QorePayTest is Test {
    address constant PQC_VERIFY = 0x0000000000000000000000000000000000000a01;
    address constant PQC_KEYS = 0x0000000000000000000000000000000000000a02;

    QorePay pay;
    MockPqc keys;
    address guardian = makeAddr("guardian");
    address merchant = makeAddr("merchant");
    address buyer = makeAddr("buyer");
    address agent = makeAddr("agent");
    address stranger = makeAddr("stranger");
    address judge1 = makeAddr("judge1");
    address judge2 = makeAddr("judge2");

    bytes32 constant CAT_BILLS = "bills";
    bytes32 constant CAT_GOODS = "goods";

    function setUp() public {
        MockPqc impl = new MockPqc();
        vm.etch(PQC_VERIFY, address(impl).code);
        vm.etch(PQC_KEYS, address(impl).code);
        keys = MockPqc(PQC_KEYS);
        vm.store(PQC_KEYS, bytes32(uint256(0)), bytes32(uint256(0x0101))); // registered = proven = true
        vm.store(PQC_KEYS, bytes32(uint256(1)), bytes32(hex"c0ffee0000000000000000000000000000000000000000000000000000000006"));
        pay = new QorePay(guardian);

        vm.deal(buyer, 100 ether);
        vm.deal(merchant, 10 ether);
        vm.deal(judge1, 10 ether);
        vm.deal(judge2, 10 ether);
        vm.deal(agent, 10 ether);

        vm.prank(merchant);
        pay.registerMerchant("Test Shop");
        vm.prank(buyer);
        pay.deposit{value: 50 ether}();
        // Agent: 2 QOR per payment, 3 QOR per day, bills capped at 1 QOR.
        bytes32[] memory cats = new bytes32[](1);
        cats[0] = CAT_BILLS;
        uint256[] memory caps = new uint256[](1);
        caps[0] = 1 ether;
        vm.prank(buyer);
        pay.linkAgent(agent, 2 ether, 3 ether, block.timestamp + 7 days, cats, caps);
    }

    function mkInvoice(uint256 amount, bytes32 cat) internal returns (uint256 id) {
        vm.prank(merchant);
        id = pay.createInvoice(buyer, amount, block.timestamp + 1 days, cat, "test invoice");
    }

    function pqSign(uint256 invoiceId, bytes32 action, uint256 amount) internal view returns (bytes memory) {
        bytes memory msg_ = pay._pqMessage(invoiceId, action, amount, pay.pqNonce());
        return abi.encodePacked(keccak256(abi.encodePacked("ok", hex"c0ffee", msg_)));
    }

    function test_merchantRegistration() public view {
        (string memory name, address payout, uint256 completed, uint256 lost, bool reg) = pay.merchants(merchant);
        assertEq(name, "Test Shop");
        assertEq(payout, merchant);
        assertEq(completed, 0);
        assertEq(lost, 0);
        assertTrue(reg);
    }

    function test_createInvoiceRequiresMerchant() public {
        vm.prank(stranger);
        vm.expectRevert(QorePay.NotMerchant.selector);
        pay.createInvoice(buyer, 1 ether, block.timestamp + 1 days, CAT_GOODS, "x");
    }

    function test_agentPaySuccess() public {
        uint256 id = mkInvoice(1 ether, CAT_GOODS);
        vm.prank(agent);
        pay.agentPay(id);
        (,,,,, uint256 paidAt,,,, QorePay.Status status,) = _invoice(id);
        assertEq(uint256(status), uint256(QorePay.Status.Paid));
        assertGt(paidAt, 0);
        assertEq(pay.balances(buyer), 49 ether);
    }

    function test_agentPayNotLinked() public {
        uint256 id = mkInvoice(1 ether, CAT_GOODS);
        vm.prank(stranger);
        vm.expectRevert("agent not linked");
        pay.agentPay(id);
    }

    function test_agentPayOverPerTxCap() public {
        // 2.5 QOR > 2 QOR per-tx cap (and > 1 QOR bills cap); use goods.
        uint256 id = mkInvoice(2.5 ether, CAT_GOODS);
        vm.prank(agent);
        vm.expectRevert("over per-tx cap");
        pay.agentPay(id);
    }

    function test_agentPayOverCategoryCap() public {
        // 1.5 QOR bills: under the 2 QOR per-tx cap, over the 1 QOR bills cap.
        uint256 id = mkInvoice(1.5 ether, CAT_BILLS);
        vm.prank(agent);
        vm.expectRevert("over category cap");
        pay.agentPay(id);
    }

    function test_agentPayOverDailyCap() public {
        uint256 a = mkInvoice(2 ether, CAT_GOODS);
        uint256 b = mkInvoice(1.5 ether, CAT_GOODS);
        vm.prank(agent);
        pay.agentPay(a); // 2 spent of 3 daily
        vm.prank(agent);
        vm.expectRevert("over daily cap");
        pay.agentPay(b); // 2 + 1.5 > 3
    }

    function test_agentPayExpiredInvoice() public {
        uint256 id = mkInvoice(1 ether, CAT_GOODS);
        vm.warp(block.timestamp + 2 days);
        vm.prank(agent);
        vm.expectRevert("invoice expired");
        pay.agentPay(id);
    }

    function test_buyerDirectPay() public {
        uint256 id = mkInvoice(5 ether, CAT_GOODS); // over agent caps, buyer pays directly
        vm.prank(buyer);
        pay.agentPay(id);
        (, , , , , , , , , QorePay.Status status,) = _invoice(id);
        assertEq(uint256(status), uint256(QorePay.Status.Paid));
    }

    function test_agentPayBatchPartial() public {
        uint256 okId = mkInvoice(1 ether, CAT_GOODS);
        uint256 badId = mkInvoice(2.5 ether, CAT_GOODS); // over cap
        uint256[] memory ids = new uint256[](2);
        ids[0] = okId;
        ids[1] = badId;
        vm.prank(agent);
        uint256 paid = pay.agentPayBatch(ids);
        assertEq(paid, 1);
        (, , , , , , , , , QorePay.Status s1,) = _invoice(okId);
        (, , , , , , , , , QorePay.Status s2,) = _invoice(badId);
        assertEq(uint256(s1), uint256(QorePay.Status.Paid));
        assertEq(uint256(s2), uint256(QorePay.Status.Pending));
    }

    function test_confirmDeliveryReleases() public {
        uint256 id = mkInvoice(1 ether, CAT_GOODS);
        vm.prank(agent);
        pay.agentPay(id);
        uint256 before = merchant.balance;
        vm.prank(merchant);
        pay.confirmDelivery(id, "");
        assertEq(merchant.balance, before + 1 ether);
        (, , , , , , , , , QorePay.Status status,) = _invoice(id);
        assertEq(uint256(status), uint256(QorePay.Status.Released));
    }

    function test_claimReleaseAfterDelay() public {
        uint256 id = mkInvoice(1 ether, CAT_GOODS);
        vm.prank(agent);
        pay.agentPay(id);
        vm.prank(stranger);
        vm.expectRevert(QorePay.NotDue.selector);
        pay.claimRelease(id, "");
        vm.warp(block.timestamp + 61 minutes);
        vm.prank(stranger);
        pay.claimRelease(id, "");
        (, , , , , , , , , QorePay.Status status,) = _invoice(id);
        assertEq(uint256(status), uint256(QorePay.Status.Released));
    }

    function test_disputeRuleReleaseFinalize() public {
        uint256 id = mkInvoice(1 ether, CAT_GOODS);
        vm.prank(agent);
        pay.agentPay(id);
        vm.prank(buyer);
        pay.openDispute(id, "goods never arrived");
        vm.prank(judge1);
        pay.registerJudge{value: 0.5 ether}();
        vm.prank(judge1);
        pay.rule(id, true); // release to merchant
        vm.prank(stranger);
        vm.expectRevert(QorePay.NoAppealWindow.selector);
        pay.finalizeRuling(id, "");
        vm.warp(block.timestamp + 61 minutes);
        uint256 before = merchant.balance;
        pay.finalizeRuling(id, "");
        assertEq(merchant.balance, before + 1 ether);
    }

    function test_disputeRuleRefundFinalize() public {
        uint256 id = mkInvoice(1 ether, CAT_GOODS);
        vm.prank(agent);
        pay.agentPay(id);
        vm.prank(buyer);
        pay.openDispute(id, "wrong item");
        vm.prank(judge1);
        pay.registerJudge{value: 0.5 ether}();
        vm.prank(judge1);
        pay.rule(id, false); // refund buyer
        vm.warp(block.timestamp + 61 minutes);
        pay.finalizeRuling(id, "");
        assertEq(pay.balances(buyer), 50 ether); // 50 - 1 paid + 1 refunded
        (, , , , , , , , , QorePay.Status status,) = _invoice(id);
        assertEq(uint256(status), uint256(QorePay.Status.Refunded));
    }

    function test_appealOverturnSlashesFirstJudge() public {
        uint256 id = mkInvoice(1 ether, CAT_GOODS);
        vm.prank(agent);
        pay.agentPay(id);
        vm.prank(buyer);
        pay.openDispute(id, "bad goods");
        vm.prank(judge1);
        pay.registerJudge{value: 0.5 ether}();
        vm.prank(judge2);
        pay.registerJudge{value: 0.5 ether}();
        vm.prank(judge1);
        pay.rule(id, true); // first ruling: release
        vm.prank(buyer);
        pay.appeal{value: 0.1 ether}(id);
        uint256 buyerBefore = buyer.balance;
        vm.prank(judge2);
        pay.ruleAppeal(id, false, ""); // overturn: refund
        // Buyer gets: appeal bond back (0.1) + half the first judge bond (0.25)
        assertEq(buyer.balance, buyerBefore + 0.35 ether);
        assertEq(pay.judgeBond(judge1), 0.25 ether);
        assertEq(pay.balances(buyer), 50 ether);
    }

    function test_appealConfirmPaysFirstJudge() public {
        uint256 id = mkInvoice(1 ether, CAT_GOODS);
        vm.prank(agent);
        pay.agentPay(id);
        vm.prank(buyer);
        pay.openDispute(id, "bad goods");
        vm.prank(judge1);
        pay.registerJudge{value: 0.5 ether}();
        vm.prank(judge2);
        pay.registerJudge{value: 0.5 ether}();
        vm.prank(judge1);
        pay.rule(id, true);
        vm.prank(buyer);
        pay.appeal{value: 0.1 ether}(id);
        uint256 j1Before = judge1.balance;
        vm.prank(judge2);
        pay.ruleAppeal(id, true, ""); // confirm release
        assertEq(judge1.balance, j1Before + 0.1 ether); // appeal bond to first judge
    }

    function test_ruleAppealSameJudgeReverts() public {
        uint256 id = mkInvoice(1 ether, CAT_GOODS);
        vm.prank(agent);
        pay.agentPay(id);
        vm.prank(buyer);
        pay.openDispute(id, "x");
        vm.prank(judge1);
        pay.registerJudge{value: 0.5 ether}();
        vm.prank(judge1);
        pay.rule(id, true);
        vm.prank(buyer);
        pay.appeal{value: 0.1 ether}(id);
        vm.prank(judge1);
        vm.expectRevert(QorePay.SameJudge.selector);
        pay.ruleAppeal(id, false, "");
    }

    function test_ruleRequiresJudgeBond() public {
        uint256 id = mkInvoice(1 ether, CAT_GOODS);
        vm.prank(agent);
        pay.agentPay(id);
        vm.prank(buyer);
        pay.openDispute(id, "x");
        vm.prank(stranger);
        vm.expectRevert(QorePay.NotJudge.selector);
        pay.rule(id, true);
    }

    function test_revokeAgentBlocksPay() public {
        uint256 id = mkInvoice(1 ether, CAT_GOODS);
        vm.prank(buyer);
        pay.revokeAgent(agent);
        vm.prank(agent);
        vm.expectRevert("agent revoked");
        pay.agentPay(id);
    }

    function test_agentLinkExpiryBlocksPay() public {
        // Long invoice expiry (30 days) so the 7-day agent link expires first.
        vm.prank(merchant);
        uint256 id = pay.createInvoice(buyer, 1 ether, block.timestamp + 30 days, CAT_GOODS, "long");
        vm.warp(block.timestamp + 8 days);
        vm.prank(agent);
        vm.expectRevert("agent link expired");
        pay.agentPay(id);
    }

    function test_pqGuardHighValueBadSigReverts() public {
        // 6 QOR > 5 QOR PQ threshold: release needs a valid guardian sig.
        uint256 id = mkInvoice(6 ether, CAT_GOODS);
        vm.prank(buyer); // buyer pays directly (over agent caps)
        pay.agentPay(id);
        vm.prank(merchant);
        vm.expectRevert(QorePay.BadPqcSignature.selector);
        pay.confirmDelivery(id, hex"deadbeef");
    }

    function test_pqGuardHighValueGoodSigWorks() public {
        uint256 id = mkInvoice(6 ether, CAT_GOODS);
        vm.prank(buyer);
        pay.agentPay(id);
        bytes memory sig = pqSign(id, "release", 6 ether);
        uint256 before = merchant.balance;
        vm.prank(merchant);
        pay.confirmDelivery(id, sig);
        assertEq(merchant.balance, before + 6 ether);
        assertEq(pay.pqNonce(), 1);
    }

    function test_pqGuardLowValueNoSig() public {
        uint256 id = mkInvoice(1 ether, CAT_GOODS);
        vm.prank(agent);
        pay.agentPay(id);
        vm.prank(merchant);
        pay.confirmDelivery(id, "");
        assertEq(pay.pqNonce(), 0);
    }

    function test_subscriptionPeriodInvoices() public {
        vm.prank(merchant);
        uint256 subId = pay.createSubscription(buyer, 1 ether, 2, 1 days, CAT_GOODS, "monthly box");
        vm.prank(merchant);
        uint256 inv1 = pay.mintPeriodInvoice(subId);
        vm.prank(agent);
        pay.agentPay(inv1);
        vm.warp(block.timestamp + 1 days + 1);
        vm.prank(merchant);
        uint256 inv2 = pay.mintPeriodInvoice(subId);
        assertTrue(inv2 != inv1);
        vm.prank(agent);
        pay.agentPay(inv2);
        (,,,,, uint256 periodsPaid,,,,, bool active) = _sub(subId);
        assertEq(periodsPaid, 2);
        assertFalse(active);
    }

    function test_markExpired() public {
        uint256 id = mkInvoice(1 ether, CAT_GOODS);
        vm.warp(block.timestamp + 2 days);
        pay.markExpired(id);
        (, , , , , , , , , QorePay.Status status,) = _invoice(id);
        assertEq(uint256(status), uint256(QorePay.Status.Expired));
    }

    // ---- helpers to unpack structs (Solidity returns tuples) ----
    function _invoice(uint256 id)
        internal
        view
        returns (
            uint256, address, address, uint256, uint256, uint256, uint256, bytes32, string memory, QorePay.Status, uint256
        )
    {
        return pay.invoices(id);
    }

    function _sub(uint256 id)
        internal
        view
        returns (uint256, address, address, uint256, uint256, uint256, uint256, uint256, bytes32, string memory, bool)
    {
        return pay.subscriptions(id);
    }
}
