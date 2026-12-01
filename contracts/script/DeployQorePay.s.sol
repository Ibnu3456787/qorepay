// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {QorePay} from "../src/QorePay.sol";
import {QoreUSD} from "../src/QoreUSD.sol";

/// Deploys QorePay + QoreUSD on the QoreChain diana testnet (EVM chain 9800).
///   forge script script/DeployQorePay.s.sol --rpc-url qorechain_testnet --broadcast
/// Needs a live EVM window for the deployer (see agent/window.mjs).
/// Env: PRIVATE_KEY (deployer), GUARDIAN (defaults to deployer).
contract DeployQorePay is Script {
    function run() external {
        uint256 key = vm.envUint("PRIVATE_KEY");
        address guardian = vm.envOr("GUARDIAN", vm.addr(key));
        vm.startBroadcast(key);
        QorePay qorePay = new QorePay(guardian);
        QoreUSD qusd = new QoreUSD();
        vm.stopBroadcast();
        console.log("QorePay", address(qorePay));
        console.log("QoreUSD", address(qusd));
        console.log("guardian", guardian);
    }
}
