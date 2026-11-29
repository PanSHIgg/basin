// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {ConstantProductPair} from "../src/ConstantProductPair.sol";
import {DemoToken} from "../src/DemoToken.sol";
import {DexRouter} from "../src/DexRouter.sol";
import {IWrappedMON} from "../src/interfaces/IWrappedMON.sol";
import {NetworkConfig} from "./NetworkConfig.sol";

contract Seed is NetworkConfig {
    error ApprovalFailed(address token);
    error InsufficientTokenBalance(address token);
    error PoolAlreadySeeded(address pair);
    error WrongPoolRouter(address pair);
    error WrongWrappedToken(address token);

    function run(address router, address wmonPair, address tokenPair)
        external
        returns (uint256 wmonLpOut, uint256 tokenLpOut)
    {
        if (block.chainid == ANVIL_CHAIN_ID) {
            return runWithAmounts(router, wmonPair, tokenPair, 100 ether, 4_000 ether, 100 ether, 1_000 ether);
        }
        return runWithAmounts(router, wmonPair, tokenPair, 1 ether, 40 ether, 100 ether, 1_000 ether);
    }

    function runWithAmounts(
        address routerAddress,
        address wmonPairAddress,
        address tokenPairAddress,
        uint256 wmonAmount,
        uint256 mockUsdAmount,
        uint256 tokenAAmount,
        uint256 tokenBAmount
    ) public returns (uint256 wmonLpOut, uint256 tokenLpOut) {
        bool isTestnet = _isMonadTestnet();
        DexRouter router = DexRouter(routerAddress);
        ConstantProductPair wmonPair = ConstantProductPair(wmonPairAddress);
        ConstantProductPair tokenPair = ConstantProductPair(tokenPairAddress);
        _checkPool(routerAddress, wmonPair);
        _checkPool(routerAddress, tokenPair);

        vm.startBroadcast();
        (, address seeder,) = vm.readCallers();
        wmonLpOut = _seedWmonPool(router, wmonPair, seeder, wmonAmount, mockUsdAmount, isTestnet);
        tokenLpOut = _seedTokenPool(router, tokenPair, seeder, tokenAAmount, tokenBAmount);
        vm.stopBroadcast();
    }

    function _checkPool(address router, ConstantProductPair pair) private view {
        if (pair.router() != router) revert WrongPoolRouter(address(pair));
        if (pair.totalSupply() != 0) revert PoolAlreadySeeded(address(pair));
    }

    function _seedWmonPool(
        DexRouter router,
        ConstantProductPair pair,
        address seeder,
        uint256 wmonAmount,
        uint256 mockUsdAmount,
        bool isTestnet
    ) private returns (uint256 lpOut) {
        IWrappedMON wmon = IWrappedMON(address(pair.token0()));
        DemoToken mockUsd = DemoToken(address(pair.token1()));
        if (isTestnet && address(wmon) != MONAD_TESTNET_WMON) revert WrongWrappedToken(address(wmon));
        (,, uint256 minLpOut) = router.previewAddLiquidity(pair, wmonAmount, mockUsdAmount);

        _claimIfNeeded(mockUsd, seeder, mockUsdAmount);
        uint256 wrappedBalance = wmon.balanceOf(seeder);
        if (wrappedBalance < wmonAmount) wmon.deposit{value: wmonAmount - wrappedBalance}();
        if (!wmon.approve(address(pair), wmonAmount)) revert ApprovalFailed(address(wmon));
        if (!mockUsd.approve(address(pair), mockUsdAmount)) revert ApprovalFailed(address(mockUsd));
        (,, lpOut) = router.addLiquidity(pair, wmonAmount, mockUsdAmount, minLpOut, block.timestamp + 15 minutes);
    }

    function _seedTokenPool(
        DexRouter router,
        ConstantProductPair pair,
        address seeder,
        uint256 tokenAAmount,
        uint256 tokenBAmount
    ) private returns (uint256 lpOut) {
        DemoToken tokenA = DemoToken(address(pair.token0()));
        DemoToken tokenB = DemoToken(address(pair.token1()));
        (,, uint256 minLpOut) = router.previewAddLiquidity(pair, tokenAAmount, tokenBAmount);

        _claimIfNeeded(tokenA, seeder, tokenAAmount);
        _claimIfNeeded(tokenB, seeder, tokenBAmount);
        if (!tokenA.approve(address(pair), tokenAAmount)) revert ApprovalFailed(address(tokenA));
        if (!tokenB.approve(address(pair), tokenBAmount)) revert ApprovalFailed(address(tokenB));
        (,, lpOut) = router.addLiquidity(pair, tokenAAmount, tokenBAmount, minLpOut, block.timestamp + 15 minutes);
    }

    function _claimIfNeeded(DemoToken token, address account, uint256 amount) private {
        if (token.balanceOf(account) >= amount) return;
        if (!token.hasClaimed(account)) token.claim();
        if (token.balanceOf(account) < amount) revert InsufficientTokenBalance(address(token));
    }
}
