// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

library AmmMath {
    error DustAmount();
    error InsufficientLiquidity();
    error PoolNotInitialized();
    error ReserveLimit();
    error InvariantViolation();

    uint256 internal constant MINIMUM_LIQUIDITY = 1_000;
    uint256 internal constant MAX_RESERVE = type(uint112).max;
    uint256 private constant FEE_SCALE = 1_000;
    uint256 private constant SWAP_FEE = 3;

    function quoteAdd(uint256 reserve0, uint256 reserve1, uint256 supply, uint256 max0, uint256 max1)
        internal
        pure
        returns (uint256 amount0, uint256 amount1, uint256 lpOut)
    {
        if (max0 == 0 || max1 == 0) revert DustAmount();
        if (supply == 0) {
            _checkIncrease(reserve0, max0);
            _checkIncrease(reserve1, max1);
            uint256 initialShares = Math.sqrt(max0 * max1);
            if (initialShares <= MINIMUM_LIQUIDITY) revert DustAmount();
            return (max0, max1, initialShares - MINIMUM_LIQUIDITY);
        }

        if (reserve0 == 0 || reserve1 == 0) revert InsufficientLiquidity();
        _checkIncrease(reserve0, 0);
        _checkIncrease(reserve1, 0);
        max0 = Math.min(max0, MAX_RESERVE - reserve0);
        max1 = Math.min(max1, MAX_RESERVE - reserve1);
        if (max0 * reserve1 <= max1 * reserve0) {
            (amount0, amount1) = (max0, max0 * reserve1 / reserve0);
        } else {
            (amount0, amount1) = (max1 * reserve0 / reserve1, max1);
        }
        lpOut = Math.min(Math.mulDiv(amount0, supply, reserve0), Math.mulDiv(amount1, supply, reserve1));
        if (lpOut == 0) revert DustAmount();
    }

    function quoteRemove(uint256 reserve0, uint256 reserve1, uint256 supply, uint256 lpIn)
        internal
        pure
        returns (uint256 amount0, uint256 amount1)
    {
        if (supply == 0) revert PoolNotInitialized();
        if (lpIn > supply) revert InsufficientLiquidity();
        amount0 = Math.mulDiv(lpIn, reserve0, supply);
        amount1 = Math.mulDiv(lpIn, reserve1, supply);
        if (amount0 == 0 || amount1 == 0) revert DustAmount();
    }

    function quoteSwap(uint256 reserveIn, uint256 reserveOut, uint256 amountIn)
        internal
        pure
        returns (uint256 amountOut)
    {
        if (amountIn == 0) revert DustAmount();
        if (reserveIn == 0 || reserveOut == 0) revert InsufficientLiquidity();
        _checkIncrease(reserveIn, amountIn);
        _checkIncrease(reserveOut, 0);
        uint256 inputAfterFee = amountIn * (FEE_SCALE - SWAP_FEE);
        amountOut = inputAfterFee * reserveOut / (reserveIn * FEE_SCALE + inputAfterFee);
        if (amountOut == 0) revert DustAmount();
    }

    function enforceSwapInvariant(
        uint256 reserve0,
        uint256 reserve1,
        uint256 balance0,
        uint256 balance1,
        bool zeroForOne,
        uint256 amountIn
    ) internal pure {
        _checkIncrease(balance0, 0);
        _checkIncrease(balance1, 0);
        uint256 adjusted0 = balance0 * FEE_SCALE - (zeroForOne ? amountIn * SWAP_FEE : 0);
        uint256 adjusted1 = balance1 * FEE_SCALE - (zeroForOne ? 0 : amountIn * SWAP_FEE);
        // The uint112 bound leaves room for both scaled balances in a uint256 product.
        if (adjusted0 * adjusted1 < reserve0 * reserve1 * (FEE_SCALE ** 2)) revert InvariantViolation();
    }

    function _checkIncrease(uint256 reserve, uint256 amount) private pure {
        if (reserve > MAX_RESERVE || amount > MAX_RESERVE - reserve) revert ReserveLimit();
    }
}
