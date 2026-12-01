// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {QorePay} from "../src/QorePay.sol";
import {QoreNFT} from "../src/QoreNFT.sol";
import {QoreMarket} from "../src/QoreMarket.sol";
import {MockPqc} from "./MockPqc.sol";

contract QoreMarketTest is Test {
    address constant PQC_VERIFY = 0x0000000000000000000000000000000000000a01;
    address constant PQC_KEYS = 0x0000000000000000000000000000000000000a02;

    QorePay pay;
    QoreNFT nft;
    QoreMarket market;

    address guardian = makeAddr("guardian");
    address seller = makeAddr("seller");
    address buyer = makeAddr("buyer");
    address agent = makeAddr("agent");
    address judge1 = makeAddr("judge1");
    address stranger = makeAddr("stranger");

    bytes32 constant CAT_NFT = "nft";

    function setUp() public {
        MockPqc impl = new MockPqc();
        vm.etch(PQC_VERIFY, address(impl).code);
        vm.etch(PQC_KEYS, address(impl).code);
        vm.store(PQC_KEYS, bytes32(uint256(0)), bytes32(uint256(0x0101)));
        vm.store(PQC_KEYS, bytes32(uint256(1)), bytes32(hex"c0ffee0000000000000000000000000000000000000000000000000000000006"));
        pay = new QorePay(guardian);
        nft = new QoreNFT();
        market = new QoreMarket(address(nft), address(pay));

        vm.deal(seller, 100 ether);
        vm.deal(buyer, 100 ether);
        vm.deal(agent, 10 ether);
        vm.deal(judge1, 10 ether);
        vm.deal(stranger, 10 ether);

        vm.prank(seller);
        pay.registerMerchant("NFT Seller");
        vm.prank(buyer);
        pay.deposit{value: 50 ether}();
        vm.prank(buyer);
        pay.linkAgent(agent, 2 ether, 5 ether, block.timestamp + 7 days, new bytes32[](0), new uint256[](0));

        // Seller owns two NFTs.
        nft.mint(seller, "ipfs://qore/1");
        nft.mint(seller, "ipfs://qore/2");
    }

    function mkInvoice(uint256 amount) internal returns (uint256 id) {
        vm.prank(seller);
        id = pay.createInvoice(buyer, amount, block.timestamp + 1 days, CAT_NFT, "nft sale");
    }

    function mkListing(uint256 tokenId, uint256 price) internal returns (uint256 listingId, uint256 invoiceId) {
        invoiceId = mkInvoice(price);
        vm.startPrank(seller);
        nft.approve(address(market), tokenId);
        listingId = market.list(tokenId, invoiceId);
        vm.stopPrank();
    }

    function _status(uint256 invoiceId) internal view returns (QorePay.Status) {
        (,,,,,,,,, QorePay.Status s,) = pay.invoices(invoiceId);
        return s;
    }

    function test_mintAssignsOwnerAndUri() public view {
        assertEq(nft.ownerOf(1), seller);
        assertEq(nft.balanceOf(seller), 2);
        assertEq(nft.tokenURI(1), "ipfs://qore/1");
        assertEq(nft.nextTokenId(), 3);
    }

    function test_nftTransferAndApproval() public {
        vm.prank(seller);
        nft.transferFrom(seller, buyer, 1);
        assertEq(nft.ownerOf(1), buyer);
        vm.prank(buyer);
        nft.approve(stranger, 1);
        vm.prank(stranger);
        nft.transferFrom(buyer, seller, 1);
        assertEq(nft.ownerOf(1), seller);
    }

    function test_nftSafeTransferToMarket() public {
        vm.prank(seller);
        nft.safeTransferFrom(seller, address(market), 1);
        assertEq(nft.ownerOf(1), address(market));
    }

    function test_listMovesNftToMarket() public {
        (uint256 listingId, uint256 invoiceId) = mkListing(1, 1 ether);
        assertEq(nft.ownerOf(1), address(market));
        (uint256 id, uint256 tokenId, address lSeller, address lBuyer, uint256 lInvoice, uint256 price, bool active) =
            market.listings(listingId);
        assertEq(id, listingId);
        assertEq(tokenId, 1);
        assertEq(lSeller, seller);
        assertEq(lBuyer, buyer);
        assertEq(lInvoice, invoiceId);
        assertEq(price, 1 ether);
        assertTrue(active);
    }

    function test_listRequiresMerchantInvoice() public {
        // A stranger (not a registered merchant) cannot even create the
        // invoice, so listing against a stranger-made invoice is impossible;
        // here the invoice belongs to another merchant's sale.
        address otherMerchant = makeAddr("otherMerchant");
        vm.deal(otherMerchant, 10 ether);
        vm.prank(otherMerchant);
        pay.registerMerchant("Other");
        vm.prank(otherMerchant);
        uint256 otherInvoice = pay.createInvoice(buyer, 1 ether, block.timestamp + 1 days, CAT_NFT, "x");
        vm.startPrank(seller);
        nft.approve(address(market), 1);
        vm.expectRevert(QoreMarket.BadInvoice.selector);
        market.list(1, otherInvoice);
        vm.stopPrank();
    }

    function test_listRequiresPendingInvoice() public {
        (uint256 listingId, uint256 invoiceId) = mkListing(1, 1 ether);
        // The same invoice is now referenced by a live listing; listing the
        // second NFT against it still works (status Pending), but after the
        // buyer pays it, a fresh listing against it must fail.
        vm.prank(agent);
        pay.agentPay(invoiceId);
        assertEq(uint256(_status(invoiceId)), uint256(QorePay.Status.Paid));
        vm.startPrank(seller);
        nft.approve(address(market), 2);
        vm.expectRevert(QoreMarket.BadInvoice.selector);
        market.list(2, invoiceId);
        vm.stopPrank();
        // Original listing is untouched.
        (, , , , , , bool active) = market.listings(listingId);
        assertTrue(active);
    }

    function test_fullSaleClaimAfterRelease() public {
        (uint256 listingId, uint256 invoiceId) = mkListing(1, 1 ether);
        vm.prank(agent);
        pay.agentPay(invoiceId);
        // Not released yet: claim must fail.
        vm.expectRevert(QoreMarket.InvoiceNotReleased.selector);
        market.claimAfterRelease(listingId);
        // Merchant confirms delivery -> escrow releases to the seller.
        uint256 sellerBefore = seller.balance;
        vm.prank(seller);
        pay.confirmDelivery(invoiceId, "");
        assertEq(seller.balance, sellerBefore + 1 ether);
        // Anyone (here: a stranger) can trigger the NFT delivery.
        vm.prank(stranger);
        market.claimAfterRelease(listingId);
        assertEq(nft.ownerOf(1), buyer);
        (, , , , , , bool active) = market.listings(listingId);
        assertFalse(active);
    }

    function test_autoReleaseThenClaim() public {
        (uint256 listingId, uint256 invoiceId) = mkListing(1, 1 ether);
        vm.prank(buyer);
        pay.agentPay(invoiceId); // buyer pays directly
        vm.warp(block.timestamp + 61 minutes);
        pay.claimRelease(invoiceId, "");
        assertEq(uint256(_status(invoiceId)), uint256(QorePay.Status.Released));
        market.claimAfterRelease(listingId);
        assertEq(nft.ownerOf(1), buyer);
    }

    function test_disputeRefundThenReclaim() public {
        (uint256 listingId, uint256 invoiceId) = mkListing(1, 1 ether);
        vm.prank(agent);
        pay.agentPay(invoiceId);
        vm.prank(buyer);
        pay.openDispute(invoiceId, "nft not as described");
        // While disputed the NFT is locked: neither claim nor reclaim works.
        vm.expectRevert(QoreMarket.InvoiceNotReleased.selector);
        market.claimAfterRelease(listingId);
        vm.prank(seller);
        vm.expectRevert(QoreMarket.InvoiceNotRefundable.selector);
        market.reclaim(listingId);
        // Judge rules refund; after the appeal window it finalizes.
        vm.prank(judge1);
        pay.registerJudge{value: 0.5 ether}();
        vm.prank(judge1);
        pay.rule(invoiceId, false);
        vm.warp(block.timestamp + 61 minutes);
        pay.finalizeRuling(invoiceId, "");
        assertEq(uint256(_status(invoiceId)), uint256(QorePay.Status.Refunded));
        assertEq(pay.balances(buyer), 50 ether);
        // Seller reclaims the NFT.
        vm.prank(seller);
        market.reclaim(listingId);
        assertEq(nft.ownerOf(1), seller);
    }

    function test_reclaimOnExpiredInvoice() public {
        (uint256 listingId, uint256 invoiceId) = mkListing(1, 1 ether);
        vm.warp(block.timestamp + 2 days);
        pay.markExpired(invoiceId);
        assertEq(uint256(_status(invoiceId)), uint256(QorePay.Status.Expired));
        vm.prank(seller);
        market.reclaim(listingId);
        assertEq(nft.ownerOf(1), seller);
    }

    function test_reclaimOnlySeller() public {
        (uint256 listingId, uint256 invoiceId) = mkListing(1, 1 ether);
        vm.warp(block.timestamp + 2 days);
        pay.markExpired(invoiceId);
        vm.prank(buyer);
        vm.expectRevert(QoreMarket.NotSeller.selector);
        market.reclaim(listingId);
    }

    function test_claimTwiceReverts() public {
        (uint256 listingId, uint256 invoiceId) = mkListing(1, 1 ether);
        vm.prank(agent);
        pay.agentPay(invoiceId);
        vm.prank(seller);
        pay.confirmDelivery(invoiceId, "");
        market.claimAfterRelease(listingId);
        vm.expectRevert(QoreMarket.NotActive.selector);
        market.claimAfterRelease(listingId);
    }
}
