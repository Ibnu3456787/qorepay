// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {QorePay} from "../src/QorePay.sol";
import {QoreUSD} from "../src/QoreUSD.sol";
import {QoreOracle} from "../src/QoreOracle.sol";
import {QoreStake} from "../src/QoreStake.sol";
import {QoreSwap} from "../src/QoreSwap.sol";
import {QoreNFT} from "../src/QoreNFT.sol";
import {QoreMarket} from "../src/QoreMarket.sol";
import {QorePerps} from "../src/QorePerps.sol";

/// Deploys all 8 QorePay contracts on the QoreChain diana testnet (EVM chain 9800).
///   forge script script/DeployAll.s.sol --rpc-url qorechain_testnet --broadcast
/// Needs a live EVM window for the deployer (see agent/window.mjs):
///   QORE_WINDOW_TXS=12 node window.mjs open DEPLOYER   (11 txs: 8 deploys + 2 setFeeSource + 1 fundPool)
/// Env: PRIVATE_KEY (deployer), GUARDIAN (defaults to deployer).
/// Oracle initial price: 100 qUSD per QOR (18 decimals) — demo feed, deployer-controlled.
/// Perps pool funded with 5 QOR house capital.
contract DeployAll is Script {
    function run() external {
        uint256 key = vm.envUint("PRIVATE_KEY");
        address guardian = vm.envOr("GUARDIAN", vm.addr(key));
        vm.startBroadcast(key);
        QoreUSD qusd = new QoreUSD();
        QorePay qorePay = new QorePay(guardian);
        QoreOracle oracle = new QoreOracle(100e18);
        QoreStake stake = new QoreStake();
        QoreSwap swap = new QoreSwap(address(qusd), address(qorePay), address(stake));
        QoreNFT nft = new QoreNFT();
        QoreMarket market = new QoreMarket(address(nft), address(qorePay));
        QorePerps perps = new QorePerps(address(oracle), address(qorePay), address(stake));
        stake.setFeeSource(address(swap), true);
        stake.setFeeSource(address(perps), true);
        perps.fundPool{value: 5 ether}();
        vm.stopBroadcast();
        console.log("QoreUSD", address(qusd));
        console.log("QorePay", address(qorePay));
        console.log("QoreOracle", address(oracle));
        console.log("QoreStake", address(stake));
        console.log("QoreSwap", address(swap));
        console.log("QoreNFT", address(nft));
        console.log("QoreMarket", address(market));
        console.log("QorePerps", address(perps));
        console.log("guardian", guardian);
    }
}
