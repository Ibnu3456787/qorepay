// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title IQorePay (minimal)
/// @notice The only QorePay surface the breadth modules need: agent links
/// (for cap checks), invoices (for the NFT market rail) and merchants.
/// Mirrors the QorePay storage layout exactly; written from scratch.
interface IQorePay {
    enum Status {
        Pending, // created, awaiting payment
        Paid, // paid, funds in escrow
        Released, // escrow released to merchant
        Refunded, // escrow refunded to buyer
        Disputed, // in dispute
        Expired // never paid before expiry
    }

    function agentLinks(address buyer, address agent)
        external
        view
        returns (
            uint256 perTxCap,
            uint256 dailyCap,
            uint256 spentToday,
            uint256 dayId,
            uint256 expiry,
            bool revoked
        );

    function invoices(uint256 id)
        external
        view
        returns (
            uint256 invoiceId,
            address merchant,
            address buyer,
            uint256 amount,
            uint256 expiry,
            uint256 paidAt,
            uint256 autoReleaseAt,
            bytes32 category,
            string memory memo,
            Status status,
            uint256 subscriptionId
        );

    function merchants(address merchant)
        external
        view
        returns (
            string memory name,
            address payout,
            uint256 completedInvoices,
            uint256 disputesLost,
            bool registered
        );
}
