// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title QoreNFT
/// @notice Minimal ERC721 written from scratch (no external libraries).
/// Only the owner (deployer) may mint; tokens carry a metadata URI string.
/// Implements the core ERC721 surface: balanceOf / ownerOf / approve /
/// setApprovalForAll / transferFrom / safeTransferFrom (with the
/// ERC721Receiver check) / tokenURI.
///
/// Testnet only (QoreChain diana, chain 9800). No mainnet, no real funds.
interface IERC721Receiver {
    function onERC721Received(address operator, address from, uint256 tokenId, bytes calldata data)
        external
        returns (bytes4);
}

contract QoreNFT {
    string public name = "Qore Collectible";
    string public symbol = "QORENFT";

    address public owner;
    uint256 public nextTokenId = 1;

    mapping(uint256 => address) public ownerOf;
    mapping(address => uint256) public balanceOf;
    mapping(uint256 => address) public getApproved;
    mapping(address => mapping(address => bool)) public isApprovedForAll;
    mapping(uint256 => string) internal _tokenURIs;

    event Transfer(address indexed from, address indexed to, uint256 indexed tokenId);
    event Approval(address indexed owner, address indexed approved, uint256 indexed tokenId);
    event ApprovalForAll(address indexed owner, address indexed operator, bool approved);

    error NotOwner();
    error NotAuthorized();
    error NonexistentToken();
    error ZeroAddress();
    error ReceiverRejected();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor() {
        owner = msg.sender;
    }

    function tokenURI(uint256 tokenId) external view returns (string memory) {
        if (ownerOf[tokenId] == address(0)) revert NonexistentToken();
        return _tokenURIs[tokenId];
    }

    /// Mint a new token to `to`. Only the contract owner (deployer) mints.
    function mint(address to, string calldata uri) external onlyOwner returns (uint256 tokenId) {
        if (to == address(0)) revert ZeroAddress();
        tokenId = nextTokenId++;
        ownerOf[tokenId] = to;
        balanceOf[to] += 1;
        _tokenURIs[tokenId] = uri;
        emit Transfer(address(0), to, tokenId);
    }

    function approve(address to, uint256 tokenId) external {
        address tokenOwner = ownerOf[tokenId];
        if (tokenOwner == address(0)) revert NonexistentToken();
        if (msg.sender != tokenOwner && !isApprovedForAll[tokenOwner][msg.sender]) revert NotAuthorized();
        getApproved[tokenId] = to;
        emit Approval(tokenOwner, to, tokenId);
    }

    function setApprovalForAll(address operator, bool approved) external {
        if (operator == address(0)) revert ZeroAddress();
        isApprovedForAll[msg.sender][operator] = approved;
        emit ApprovalForAll(msg.sender, operator, approved);
    }

    function _isApprovedOrOwner(address spender, uint256 tokenId) internal view returns (bool) {
        address tokenOwner = ownerOf[tokenId];
        return spender == tokenOwner || getApproved[tokenId] == spender
            || isApprovedForAll[tokenOwner][spender];
    }

    function transferFrom(address from, address to, uint256 tokenId) public {
        if (ownerOf[tokenId] == address(0)) revert NonexistentToken();
        if (to == address(0)) revert ZeroAddress();
        if (ownerOf[tokenId] != from) revert NotAuthorized();
        if (!_isApprovedOrOwner(msg.sender, tokenId)) revert NotAuthorized();
        _transfer(from, to, tokenId);
    }

    function safeTransferFrom(address from, address to, uint256 tokenId) external {
        transferFrom(from, to, tokenId);
        if (to.code.length > 0) {
            bytes4 retval = IERC721Receiver(to).onERC721Received(msg.sender, from, tokenId, "");
            if (retval != IERC721Receiver.onERC721Received.selector) revert ReceiverRejected();
        }
    }

    function _transfer(address from, address to, uint256 tokenId) internal {
        delete getApproved[tokenId];
        balanceOf[from] -= 1;
        balanceOf[to] += 1;
        ownerOf[tokenId] = to;
        emit Transfer(from, to, tokenId);
    }
}
