// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {ConstantProductPair} from "./ConstantProductPair.sol";

contract DexRouter {
    error DeadlineExpired(uint256 deadline);
    error InsufficientOutput(uint256 actual, uint256 minimum);
    error InsufficientLpOut(uint256 actual, uint256 minimum);
    error InsufficientWithdrawal(uint256 amount0, uint256 amount1);
    error InvalidPair(address pair);

    modifier beforeDeadline(uint256 deadline) {
        // The timestamp only limits the caller's execution window.
        // forge-lint: disable-next-line(block-timestamp)
        if (block.timestamp > deadline) revert DeadlineExpired(deadline);
        _;
    }

    modifier validPair(ConstantProductPair pair) {
        if (pair.router() != address(this)) revert InvalidPair(address(pair));
        _;
    }

    function previewSwapExactIn(ConstantProductPair pair, address tokenIn, uint256 amountIn)
        external
        view
        validPair(pair)
        returns (uint256 amountOut)
    {
        return pair.quoteSwapExactIn(tokenIn, amountIn);
    }

    function previewAddLiquidity(ConstantProductPair pair, uint256 amount0Max, uint256 amount1Max)
        external
        view
        validPair(pair)
        returns (uint256 amount0, uint256 amount1, uint256 lpOut)
    {
        return pair.quoteAddLiquidity(amount0Max, amount1Max);
    }

    function previewRemoveLiquidity(ConstantProductPair pair, uint256 lpIn)
        external
        view
        validPair(pair)
        returns (uint256 amount0, uint256 amount1)
    {
        return pair.quoteRemoveLiquidity(lpIn);
    }

    function swapExactIn(
        ConstantProductPair pair,
        address tokenIn,
        uint256 amountIn,
        uint256 minAmountOut,
        uint256 deadline
    ) external beforeDeadline(deadline) validPair(pair) returns (uint256 amountOut) {
        amountOut = pair.swapExactIn(msg.sender, tokenIn, amountIn);
        if (amountOut < minAmountOut) revert InsufficientOutput(amountOut, minAmountOut);
    }

    function addLiquidity(
        ConstantProductPair pair,
        uint256 amount0Max,
        uint256 amount1Max,
        uint256 minLpOut,
        uint256 deadline
    ) external beforeDeadline(deadline) validPair(pair) returns (uint256 amount0, uint256 amount1, uint256 lpOut) {
        (amount0, amount1, lpOut) = pair.addLiquidity(msg.sender, amount0Max, amount1Max);
        if (lpOut < minLpOut) revert InsufficientLpOut(lpOut, minLpOut);
    }

    function removeLiquidity(
        ConstantProductPair pair,
        uint256 lpIn,
        uint256 amount0Min,
        uint256 amount1Min,
        uint256 deadline
    ) external beforeDeadline(deadline) validPair(pair) returns (uint256 amount0, uint256 amount1) {
        (amount0, amount1) = pair.removeLiquidity(msg.sender, lpIn);
        if (amount0 < amount0Min || amount1 < amount1Min) revert InsufficientWithdrawal(amount0, amount1);
    }
}
