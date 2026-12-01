// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title QoreOracle
/// @notice Demo price oracle for QorePerps on the QoreChain diana testnet.
///
/// HONESTY NOTE: this is a DEMO oracle. The mark price is set by the
/// deployer (owner) via `setPrice` — there is no decentralized feed, no
/// Chainlink, no TWAP behind it on this testnet. That is fine for a
/// hackathon demo (anyone can move the price to test liquidations and PnL),
/// but it must never be presented as a production price feed: whoever
/// controls the owner key controls every position's settlement price.
/// A production version would read an aggregated on-chain feed and bound
/// per-block moves.
///
/// Price units: qUSD per 1 QOR, 18 decimals (e.g. 100e18 = $100 per QOR).
contract QoreOracle {
    address public owner;
    uint256 public price;
    uint256 public lastUpdated;

    event PriceUpdated(uint256 oldPrice, uint256 newPrice, uint256 timestamp);
    event OwnershipTransferred(address indexed oldOwner, address indexed newOwner);

    error NotOwner();
    error ZeroPrice();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor(uint256 initialPrice) {
        if (initialPrice == 0) revert ZeroPrice();
        owner = msg.sender;
        price = initialPrice;
        lastUpdated = block.timestamp;
    }

    /// Deployer-controlled demo price update. See the honesty note above.
    function setPrice(uint256 newPrice) external onlyOwner {
        if (newPrice == 0) revert ZeroPrice();
        uint256 old = price;
        price = newPrice;
        lastUpdated = block.timestamp;
        emit PriceUpdated(old, newPrice, block.timestamp);
    }

    function getPrice() external view returns (uint256) {
        return price;
    }

    function transferOwnership(address newOwner) external onlyOwner {
        require(newOwner != address(0), "zero owner");
        address old = owner;
        owner = newOwner;
        emit OwnershipTransferred(old, newOwner);
    }
}
