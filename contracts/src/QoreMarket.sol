// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IQorePay} from "./IQorePay.sol";
import {QoreNFT} from "./QoreNFT.sol";

/// @title QoreMarket
/// @notice NFT marketplace whose payment rail IS QorePay escrow.
///
/// Flow (all value moves through QorePay, never through this contract):
/// 1. The seller — who must be a registered QorePay merchant — creates a
///    QorePay invoice for a specific buyer at the NFT price.
/// 2. The seller lists: `list(tokenId, invoiceId)`. The market verifies
///    the invoice (merchant == seller, status Pending, amount > 0) and
///    takes custody of the NFT. The listing price IS the invoice amount.
/// 3. The buyer (or their linked agent, inside its QorePay caps) pays the
///    invoice via `QorePay.agentPay(invoiceId)` — escrowed in QorePay.
/// 4. Once the merchant confirms delivery / auto-release fires, the
///    invoice is Released and ANYONE may call `claimAfterRelease` — the
///    market checks the invoice status on QorePay and transfers the NFT
///    to the invoice buyer.
/// 5. If the dispute path refunds the buyer (invoice Refunded), the seller
///    reclaims the NFT via `reclaim`. An invoice that simply expires
///    unpaid (status Expired) is reclaimable the same way.
/// 6. While the invoice is Paid or Disputed, the NFT stays locked here:
///    neither side can pull it until QorePay resolves the escrow.
///
/// The market never holds payment funds and never sets prices — the
/// QorePay invoice is the single source of truth for price, buyer and
/// settlement state.
///
/// Testnet only (QoreChain diana, chain 9800). No mainnet, no real funds.
contract QoreMarket {
    QoreNFT public immutable nft;
    IQorePay public immutable qorePay;

    struct Listing {
        uint256 id;
        uint256 tokenId;
        address seller;
        address buyer;
        uint256 invoiceId;
        uint256 price;
        bool active;
    }

    uint256 public nextListingId = 1;
    mapping(uint256 => Listing) public listings;

    event Listed(
        uint256 indexed listingId, uint256 indexed tokenId, address indexed seller, address buyer, uint256 invoiceId, uint256 price
    );
    event Claimed(uint256 indexed listingId, address indexed buyer, uint256 indexed tokenId);
    event Reclaimed(uint256 indexed listingId, address indexed seller, uint256 indexed tokenId);

    error BadInvoice();
    error NotSeller();
    error NotActive();
    error InvoiceNotReleased();
    error InvoiceNotRefundable();

    constructor(address nft_, address qorePay_) {
        require(nft_ != address(0) && qorePay_ != address(0), "zero address");
        nft = QoreNFT(nft_);
        qorePay = IQorePay(qorePay_);
    }

    /// List an NFT against an existing PENDING QorePay invoice.
    /// The seller must own the NFT and have approved this market.
    function list(uint256 tokenId, uint256 invoiceId) external returns (uint256 listingId) {
        (address invMerchant, address invBuyer, uint256 amount, IQorePay.Status status) =
            _invoiceSummary(invoiceId);
        (,,,, bool registered) = qorePay.merchants(msg.sender);
        if (!registered || invMerchant != msg.sender) revert BadInvoice();
        if (status != IQorePay.Status.Pending) revert BadInvoice();
        if (amount == 0) revert BadInvoice();
        if (nft.ownerOf(tokenId) != msg.sender) revert BadInvoice();

        listingId = nextListingId++;
        listings[listingId] = Listing({
            id: listingId,
            tokenId: tokenId,
            seller: msg.sender,
            buyer: invBuyer,
            invoiceId: invoiceId,
            price: amount,
            active: true
        });
        nft.transferFrom(msg.sender, address(this), tokenId);
        emit Listed(listingId, tokenId, msg.sender, invBuyer, invoiceId, amount);
    }

    function _invoiceSummary(uint256 invoiceId)
        internal
        view
        returns (address merchant, address buyer, uint256 amount, IQorePay.Status status)
    {
        (, merchant, buyer, amount,,,,,, status,) = qorePay.invoices(invoiceId);
    }

    /// After QorePay releases the escrow (invoice Released), anyone may
    /// deliver the NFT to the invoice buyer.
    function claimAfterRelease(uint256 listingId) external {
        Listing storage l = listings[listingId];
        if (!l.active) revert NotActive();
        (,,,,,,,,, IQorePay.Status status,) = qorePay.invoices(l.invoiceId);
        if (status != IQorePay.Status.Released) revert InvoiceNotReleased();
        l.active = false;
        nft.transferFrom(address(this), l.buyer, l.tokenId);
        emit Claimed(listingId, l.buyer, l.tokenId);
    }

    /// After QorePay refunds the buyer (invoice Refunded) or the invoice
    /// expires unpaid (invoice Expired), the seller takes the NFT back.
    function reclaim(uint256 listingId) external {
        Listing storage l = listings[listingId];
        if (!l.active) revert NotActive();
        if (msg.sender != l.seller) revert NotSeller();
        (,,,,,,,,, IQorePay.Status status,) = qorePay.invoices(l.invoiceId);
        if (status != IQorePay.Status.Refunded && status != IQorePay.Status.Expired) {
            revert InvoiceNotRefundable();
        }
        l.active = false;
        nft.transferFrom(address(this), l.seller, l.tokenId);
        emit Reclaimed(listingId, l.seller, l.tokenId);
    }

    /// So the NFT contract's safeTransferFrom can deliver into this market.
    function onERC721Received(address, address, uint256, bytes calldata)
        external
        pure
        returns (bytes4)
    {
        return 0x150b7a02; // IERC721Receiver.onERC721Received.selector
    }
}
