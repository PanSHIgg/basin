// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Script} from "forge-std/Script.sol";

abstract contract NetworkConfig is Script {
    error UnsupportedChain(uint256 chainId);
    error MissingTestnetWmon();

    uint256 internal constant ANVIL_CHAIN_ID = 31_337;
    uint256 internal constant MONAD_TESTNET_CHAIN_ID = 10_143;
    address internal constant MONAD_TESTNET_WMON = 0xFb8bf4c1CC7a94c73D209a149eA2AbEa852BC541;

    function _isMonadTestnet() internal view returns (bool) {
        if (block.chainid == ANVIL_CHAIN_ID) return false;
        if (block.chainid != MONAD_TESTNET_CHAIN_ID) revert UnsupportedChain(block.chainid);
        if (MONAD_TESTNET_WMON.code.length == 0) revert MissingTestnetWmon();
        return true;
    }
}
