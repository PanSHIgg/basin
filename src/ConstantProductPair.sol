// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {AmmMath} from "./libraries/AmmMath.sol";

contract ConstantProductPair is ERC20, ReentrancyGuard {
    using SafeERC20 for IERC20;

    error OnlyRouter();
    error InvalidRouter();
    error InvalidTokenPair();
    error InvalidInputToken(address token);
    error UnexpectedInputBalance(address token);
    error LockedLiquidity();

    event LiquidityAdded(address indexed account, uint256 amount0, uint256 amount1, uint256 lpOut);
    event LiquidityRemoved(address indexed account, uint256 amount0, uint256 amount1, uint256 lpIn);
    event Swapped(address indexed account, address indexed tokenIn, uint256 amountIn, uint256 amountOut);

    uint256 public constant MINIMUM_LIQUIDITY = AmmMath.MINIMUM_LIQUIDITY;
    IERC20 public immutable token0;
    IERC20 public immutable token1;
    address public immutable router;

    constructor(IERC20 token0_, IERC20 token1_, address router_) ERC20("Basin LP", "BLP") {
        if (token0_ == token1_ || address(token0_).code.length == 0 || address(token1_).code.length == 0) {
            revert InvalidTokenPair();
        }
        if (router_ == address(0) || router_.code.length == 0) revert InvalidRouter();
        token0 = token0_;
        token1 = token1_;
        router = router_;
    }

    modifier onlyRouter() {
        if (msg.sender != router) revert OnlyRouter();
        _;
    }

    function getReserves() public view returns (uint256 reserve0, uint256 reserve1) {
        return (token0.balanceOf(address(this)), token1.balanceOf(address(this)));
    }

    function quoteAddLiquidity(uint256 amount0Max, uint256 amount1Max)
        external
        view
        returns (uint256 amount0, uint256 amount1, uint256 lpOut)
    {
        (uint256 reserve0, uint256 reserve1) = getReserves();
        return AmmMath.quoteAdd(reserve0, reserve1, totalSupply(), amount0Max, amount1Max);
    }

    function quoteRemoveLiquidity(uint256 lpIn) external view returns (uint256 amount0, uint256 amount1) {
        (uint256 reserve0, uint256 reserve1) = getReserves();
        return AmmMath.quoteRemove(reserve0, reserve1, totalSupply(), lpIn);
    }

    function quoteSwapExactIn(address tokenIn, uint256 amountIn) external view returns (uint256 amountOut) {
        bool zeroForOne = _isToken0(tokenIn);
        (uint256 reserve0, uint256 reserve1) = getReserves();
        return _quoteSwap(zeroForOne, reserve0, reserve1, amountIn);
    }

    function addLiquidity(address account, uint256 amount0Max, uint256 amount1Max)
        external
        nonReentrant
        onlyRouter
        returns (uint256 amount0, uint256 amount1, uint256 lpOut)
    {
        (uint256 reserve0, uint256 reserve1) = getReserves();
        uint256 supply = totalSupply();
        (amount0, amount1, lpOut) = AmmMath.quoteAdd(reserve0, reserve1, supply, amount0Max, amount1Max);
        // The balance reads are static calls; token transfers follow the event.
        // forge-lint: disable-next-line(reentrancy-events)
        emit LiquidityAdded(account, amount0, amount1, lpOut);
        _pull(token0, account, reserve0, amount0);
        _pull(token1, account, reserve1, amount1);

        if (supply == 0) _mint(address(this), MINIMUM_LIQUIDITY);
        _mint(account, lpOut);
    }

    function removeLiquidity(address account, uint256 lpIn)
        external
        nonReentrant
        onlyRouter
        returns (uint256 amount0, uint256 amount1)
    {
        if (account == address(this)) revert LockedLiquidity();
        (uint256 reserve0, uint256 reserve1) = getReserves();
        (amount0, amount1) = AmmMath.quoteRemove(reserve0, reserve1, totalSupply(), lpIn);
        _burn(account, lpIn);
        // As with deposits, only static balance reads precede the event.
        // forge-lint: disable-next-line(reentrancy-events)
        emit LiquidityRemoved(account, amount0, amount1, lpIn);
        token0.safeTransfer(account, amount0);
        token1.safeTransfer(account, amount1);
    }

    function swapExactIn(address account, address tokenIn, uint256 amountIn)
        external
        nonReentrant
        onlyRouter
        returns (uint256 amountOut)
    {
        bool zeroForOne = _isToken0(tokenIn);
        (uint256 reserve0, uint256 reserve1) = getReserves();
        amountOut = _quoteSwap(zeroForOne, reserve0, reserve1, amountIn);
        _pull(IERC20(tokenIn), account, zeroForOne ? reserve0 : reserve1, amountIn);
        (zeroForOne ? token1 : token0).safeTransfer(account, amountOut);

        (uint256 balance0, uint256 balance1) = getReserves();
        AmmMath.enforceSwapInvariant(reserve0, reserve1, balance0, balance1, zeroForOne, amountIn);
        emit Swapped(account, tokenIn, amountIn, amountOut);
    }

    function _quoteSwap(bool zeroForOne, uint256 reserve0, uint256 reserve1, uint256 amountIn)
        private
        view
        returns (uint256)
    {
        if (totalSupply() == 0) revert AmmMath.PoolNotInitialized();
        if (zeroForOne) return AmmMath.quoteSwap(reserve0, reserve1, amountIn);
        return AmmMath.quoteSwap(reserve1, reserve0, amountIn);
    }

    function _isToken0(address token) private view returns (bool) {
        if (token == address(token0)) return true;
        if (token == address(token1)) return false;
        revert InvalidInputToken(token);
    }

    function _pull(IERC20 token, address account, uint256 balanceBefore, uint256 amount) private {
        // The immutable router passes its caller, not a user-supplied payer address.
        // forge-lint: disable-next-line(arbitrary-send-erc20)
        token.safeTransferFrom(account, address(this), amount);
        // Exact receipts are required; transfer-tax and rebasing assets are unsupported.
        // forge-lint: disable-next-line(incorrect-strict-equality)
        if (token.balanceOf(address(this)) != balanceBefore + amount) revert UnexpectedInputBalance(address(token));
    }

    function _update(address from, address to, uint256 value) internal override {
        // The pool holds the permanent LP lock; do not let users accidentally add to it.
        if (to == address(this) && from != address(0) && value != 0) revert LockedLiquidity();
        super._update(from, to, value);
    }
}
