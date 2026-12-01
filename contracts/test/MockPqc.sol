// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// Stand-in for the QoreChain precompiles on Foundry's local EVM.
/// A signature counts as valid when it equals keccak256("ok", key, message).
/// Shared by the QorePay-adjacent test suites (swap / market / perps).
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
