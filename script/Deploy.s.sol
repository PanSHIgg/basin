// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {DemoToken} from "../src/DemoToken.sol";
import {DexRouter} from "../src/DexRouter.sol";
import {MockUSD} from "../src/MockUSD.sol";
import {PairFactory} from "../src/PairFactory.sol";
import {IWrappedMON} from "../src/interfaces/IWrappedMON.sol";
import {MockWMON} from "../test/mocks/MockWMON.sol";
import {NetworkConfig} from "./NetworkConfig.sol";

contract Deploy is NetworkConfig {
    function run()
        external
        returns (
            address mockUsd,
            address tokenA,
            address tokenB,
            address wmon,
            address router,
            address factory,
            address wmonPair,
            address tokenPair
        )
    {
        bool isTestnet = _isMonadTestnet();
        vm.startBroadcast();
        wmon = isTestnet ? MONAD_TESTNET_WMON : address(new MockWMON());
        mockUsd = address(new MockUSD());
        tokenA = address(new DemoToken("TokenA", "TokenA"));
        tokenB = address(new DemoToken("TokenB", "TokenB"));
        router = address(new DexRouter());
        factory = address(new PairFactory(router));
        wmonPair = address(PairFactory(factory).createPair(IERC20(wmon), IERC20(mockUsd)));
        tokenPair = address(PairFactory(factory).createPair(IERC20(tokenA), IERC20(tokenB)));
        vm.stopBroadcast();
    }
}
