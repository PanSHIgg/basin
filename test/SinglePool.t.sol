// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {Test} from "forge-std/Test.sol";
import {ConstantProductPair} from "../src/ConstantProductPair.sol";
import {DemoToken} from "../src/DemoToken.sol";
import {DexRouter} from "../src/DexRouter.sol";
import {MockUSD} from "../src/MockUSD.sol";
import {PairFactory} from "../src/PairFactory.sol";
import {AmmMath} from "../src/libraries/AmmMath.sol";
import {MockWMON} from "./mocks/MockWMON.sol";

contract SinglePoolTest is Test {
    MockWMON internal wmon;
    MockUSD internal usd;
    DexRouter internal dex;
    PairFactory internal factory;
    ConstantProductPair internal pair;
    address internal maker;
    address internal trader;

    function setUp() public {
        wmon = new MockWMON();
        usd = new MockUSD();
        dex = new DexRouter();
        factory = new PairFactory(address(dex));
        pair = factory.createPair(wmon, usd);
        maker = makeAddr("maker");
        trader = makeAddr("trader");
        _fund(maker);
        _fund(trader);
    }

    function testInitialLiquidityPermanentlyLocksMinimum() public {
        _seed(100 ether, 400 ether);
        assertEq(pair.totalSupply(), 200 ether);
        assertEq(pair.balanceOf(maker), 200 ether - 1_000);
        assertEq(pair.balanceOf(address(pair)), 1_000);

        vm.expectRevert(ConstantProductPair.LockedLiquidity.selector);
        vm.prank(maker);
        pair.transfer(address(pair), 1);

        uint256 shares = pair.balanceOf(maker);
        vm.prank(maker);
        dex.removeLiquidity(pair, shares, 0, 0, block.timestamp);
        assertEq(pair.totalSupply(), 1_000);
        (uint256 reserve0, uint256 reserve1) = pair.getReserves();
        assertEq(reserve0, 500);
        assertEq(reserve1, 2_000);
    }

    function testAddsOnlyOptimalAmountsAndRedeemsWithoutLpApproval() public {
        _seed(100 ether, 400 ether);
        uint256 wmonBefore = wmon.balanceOf(trader);
        uint256 usdBefore = usd.balanceOf(trader);

        (uint256 quoted0, uint256 quoted1, uint256 quotedLp) = dex.previewAddLiquidity(pair, 500 ether, 40 ether);
        assertEq(quoted0, 10 ether);
        assertEq(quoted1, 40 ether);
        assertEq(quotedLp, 20 ether);

        vm.prank(trader);
        (uint256 amount0, uint256 amount1, uint256 shares) =
            dex.addLiquidity(pair, 500 ether, 40 ether, quotedLp, block.timestamp);
        assertEq(amount0, quoted0);
        assertEq(amount1, quoted1);
        assertEq(shares, quotedLp);
        assertEq(wmon.balanceOf(trader), wmonBefore - amount0);
        assertEq(usd.balanceOf(trader), usdBefore - amount1);
        assertEq(pair.allowance(trader, address(pair)), 0);
        assertEq(pair.allowance(trader, address(dex)), 0);

        (uint256 withdraw0, uint256 withdraw1) = dex.previewRemoveLiquidity(pair, shares);
        vm.prank(trader);
        dex.removeLiquidity(pair, shares, withdraw0, withdraw1, block.timestamp);
        assertEq(pair.balanceOf(trader), 0);
        assertEq(pair.totalSupply(), 200 ether);
        assertEq(wmon.balanceOf(trader), wmonBefore);
        assertEq(usd.balanceOf(trader), usdBefore);
    }

    function testFixedFeeExampleAndReverseSwap() public {
        _seed(9.97 ether, 400 ether);
        assertEq(dex.previewSwapExactIn(pair, address(wmon), 10 ether), 200 ether);
        vm.prank(trader);
        uint256 out = dex.swapExactIn(pair, address(wmon), 10 ether, 200 ether, block.timestamp);
        assertEq(out, 200 ether);

        uint256 reverseQuote = dex.previewSwapExactIn(pair, address(usd), 20 ether);
        uint256 wmonBefore = wmon.balanceOf(trader);
        vm.prank(trader);
        out = dex.swapExactIn(pair, address(usd), 20 ether, reverseQuote, block.timestamp);
        assertEq(out, reverseQuote);
        assertEq(wmon.balanceOf(trader), wmonBefore + reverseQuote);
    }

    function testDonationBeforeSeedingDoesNotMintLpOrInitializePool() public {
        vm.startPrank(trader);
        assertTrue(wmon.transfer(address(pair), 5 ether));
        assertTrue(usd.transfer(address(pair), 9 ether));
        vm.stopPrank();

        vm.expectRevert(AmmMath.PoolNotInitialized.selector);
        dex.previewSwapExactIn(pair, address(wmon), 1 ether);
        vm.expectRevert(AmmMath.PoolNotInitialized.selector);
        dex.previewRemoveLiquidity(pair, 1);

        _seed(100 ether, 400 ether);
        assertEq(pair.totalSupply(), 200 ether);
        (uint256 reserve0, uint256 reserve1) = pair.getReserves();
        assertEq(reserve0, 105 ether);
        assertEq(reserve1, 409 ether);
    }

    function testDonationAfterSeedingIsReserveNotSwapInput() public {
        _seed(100 ether, 400 ether);
        uint256 quoteBefore = dex.previewSwapExactIn(pair, address(wmon), 10 ether);
        vm.prank(maker);
        assertTrue(wmon.transfer(address(pair), 5 ether));

        uint256 quoteAfter = dex.previewSwapExactIn(pair, address(wmon), 10 ether);
        assertLt(quoteAfter, quoteBefore);
        uint256 wmonBefore = wmon.balanceOf(trader);
        uint256 usdBefore = usd.balanceOf(trader);
        vm.prank(trader);
        assertEq(dex.swapExactIn(pair, address(wmon), 10 ether, quoteAfter, block.timestamp), quoteAfter);
        (uint256 reserve0, uint256 reserve1) = pair.getReserves();
        assertEq(reserve0, 115 ether);
        assertEq(reserve1, 400 ether - quoteAfter);
        assertEq(wmon.balanceOf(trader), wmonBefore - 10 ether);
        assertEq(usd.balanceOf(trader), usdBefore + quoteAfter);
    }

    function testStaleQuoteRevertsTransfersAndAllowanceSpend() public {
        _seed(100 ether, 400 ether);
        uint256 staleQuote = dex.previewSwapExactIn(pair, address(wmon), 10 ether);
        vm.prank(maker);
        dex.swapExactIn(pair, address(wmon), 10 ether, staleQuote, block.timestamp);
        uint256 liveQuote = dex.previewSwapExactIn(pair, address(wmon), 10 ether);
        assertLt(liveQuote, staleQuote);

        (uint256 before0, uint256 before1) = pair.getReserves();
        vm.startPrank(trader);
        assertTrue(wmon.approve(address(pair), 10 ether));
        vm.expectRevert(abi.encodeWithSelector(DexRouter.InsufficientOutput.selector, liveQuote, staleQuote));
        dex.swapExactIn(pair, address(wmon), 10 ether, staleQuote, block.timestamp);
        vm.stopPrank();

        assertEq(wmon.allowance(trader, address(pair)), 10 ether);
        _assertReserves(before0, before1);
    }

    function testLiquidityMinimumsRevertAtomically() public {
        _seed(100 ether, 400 ether);
        vm.expectRevert(abi.encodeWithSelector(DexRouter.InsufficientLpOut.selector, 20 ether, 20 ether + 1));
        vm.prank(trader);
        dex.addLiquidity(pair, 10 ether, 40 ether, 20 ether + 1, block.timestamp);

        vm.expectRevert(abi.encodeWithSelector(DexRouter.InsufficientWithdrawal.selector, 10 ether, 40 ether));
        vm.prank(maker);
        dex.removeLiquidity(pair, 20 ether, 10 ether, 40 ether + 1, block.timestamp);
        assertEq(pair.totalSupply(), 200 ether);
        _assertReserves(100 ether, 400 ether);
    }

    function testDeadlineOnAllMutations() public {
        vm.warp(100);
        bytes memory expired = abi.encodeWithSelector(DexRouter.DeadlineExpired.selector, 99);
        vm.expectRevert(expired);
        dex.swapExactIn(pair, address(wmon), 1 ether, 0, 99);
        vm.expectRevert(expired);
        dex.addLiquidity(pair, 1 ether, 1 ether, 0, 99);
        vm.expectRevert(expired);
        dex.removeLiquidity(pair, 1 ether, 0, 0, 99);
    }

    function testWrongTokenDustAndInsufficientAllowance() public {
        _seed(100 ether, 400 ether);
        vm.expectRevert(abi.encodeWithSelector(ConstantProductPair.InvalidInputToken.selector, address(pair)));
        dex.previewSwapExactIn(pair, address(pair), 1 ether);
        vm.expectRevert(AmmMath.DustAmount.selector);
        dex.previewSwapExactIn(pair, address(usd), 1);
        vm.expectRevert(AmmMath.DustAmount.selector);
        dex.previewAddLiquidity(pair, 1, 1);
        vm.expectRevert(AmmMath.DustAmount.selector);
        dex.previewRemoveLiquidity(pair, 1);

        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, address(pair), 0, 1 ether)
        );
        dex.swapExactIn(pair, address(wmon), 1 ether, 0, block.timestamp);
        _assertReserves(100 ether, 400 ether);
    }

    function testPairRejectsDirectMutations() public {
        vm.expectRevert(ConstantProductPair.OnlyRouter.selector);
        pair.addLiquidity(trader, 1 ether, 1 ether);
        vm.expectRevert(ConstantProductPair.OnlyRouter.selector);
        pair.removeLiquidity(maker, 1 ether);
        vm.expectRevert(ConstantProductPair.OnlyRouter.selector);
        pair.swapExactIn(trader, address(wmon), 1 ether);
    }

    function testReserveLimitDoesNotPreventRedeemingLp() public {
        uint256 limit = type(uint112).max;
        vm.expectRevert(AmmMath.ReserveLimit.selector);
        dex.previewAddLiquidity(pair, limit + 1, 1 ether);
        _seed(100 ether, 400 ether);
        vm.expectRevert(AmmMath.ReserveLimit.selector);
        dex.previewSwapExactIn(pair, address(wmon), limit);

        vm.deal(trader, limit);
        vm.startPrank(trader);
        wmon.deposit{value: limit}();
        assertTrue(wmon.transfer(address(pair), limit));
        vm.stopPrank();
        vm.expectRevert(AmmMath.ReserveLimit.selector);
        dex.previewSwapExactIn(pair, address(usd), 1 ether);

        uint256 shares = pair.balanceOf(maker);
        (uint256 out0, uint256 out1) = dex.previewRemoveLiquidity(pair, shares);
        vm.prank(maker);
        dex.removeLiquidity(pair, shares, out0, out1, block.timestamp);
        assertEq(pair.balanceOf(maker), 0);
        assertGt(wmon.balanceOf(maker), limit);
    }

    function testShortTransferInputDoesNotSeedPool() public {
        ShortTransferUSD shortUsd = new ShortTransferUSD();
        ConstantProductPair otherPair = factory.createPair(wmon, shortUsd);
        vm.startPrank(trader);
        shortUsd.claim();
        assertTrue(wmon.approve(address(otherPair), 1 ether));
        assertTrue(shortUsd.approve(address(otherPair), 1 ether));
        vm.expectRevert(abi.encodeWithSelector(ConstantProductPair.UnexpectedInputBalance.selector, address(shortUsd)));
        dex.addLiquidity(otherPair, 1 ether, 1 ether, 0, block.timestamp);
        vm.stopPrank();
        assertEq(otherPair.totalSupply(), 0);
        assertEq(wmon.balanceOf(address(otherPair)), 0);
        assertEq(shortUsd.balanceOf(address(otherPair)), 0);
    }

    function testFuzzSwapQuoteAndConstantProduct(uint96 raw, bool zeroForOne) public {
        _seed(100 ether, 400 ether);
        address tokenIn = zeroForOne ? address(wmon) : address(usd);
        uint256 amountIn = _bound(raw, 0.001 ether, 100 ether);
        uint256 quote = dex.previewSwapExactIn(pair, tokenIn, amountIn);
        assertGt(quote, 0);
        assertLt(quote, zeroForOne ? 400 ether : 100 ether);

        vm.prank(trader);
        assertEq(dex.swapExactIn(pair, tokenIn, amountIn, quote, block.timestamp), quote);
        (uint256 reserve0, uint256 reserve1) = pair.getReserves();
        assertGe(reserve0 * reserve1, uint256(100 ether) * uint256(400 ether));
    }

    function testFactoryIndexesPairAndRejectsDuplicates() public {
        assertEq(factory.allPairsLength(), 1);
        assertEq(factory.getPair(address(wmon), address(usd)), address(pair));
        assertEq(factory.getPair(address(usd), address(wmon)), address(pair));

        vm.expectRevert(PairFactory.PairExists.selector);
        factory.createPair(usd, wmon);
    }

    function testRouterRejectsPairOwnedByAnotherRouter() public {
        DexRouter otherRouter = new DexRouter();
        PairFactory otherFactory = new PairFactory(address(otherRouter));
        ConstantProductPair foreignPair = otherFactory.createPair(wmon, usd);
        vm.expectRevert(abi.encodeWithSelector(DexRouter.InvalidPair.selector, address(foreignPair)));
        dex.previewSwapExactIn(foreignPair, address(wmon), 1 ether);
    }

    function testOneRouterServesTwoIndependentPools() public {
        _seed(100 ether, 400 ether);
        DemoToken tokenA = new DemoToken("TokenA", "TokenA");
        DemoToken tokenB = new DemoToken("TokenB", "TokenB");
        ConstantProductPair tokenPair = factory.createPair(tokenA, tokenB);

        vm.startPrank(maker);
        tokenA.claim();
        tokenB.claim();
        assertTrue(tokenA.approve(address(tokenPair), 100 ether));
        assertTrue(tokenB.approve(address(tokenPair), 1_000 ether));
        dex.addLiquidity(tokenPair, 100 ether, 1_000 ether, 0, block.timestamp);
        vm.stopPrank();

        (uint256 tokenReserve0, uint256 tokenReserve1) = tokenPair.getReserves();
        assertEq(tokenReserve0, 100 ether);
        assertEq(tokenReserve1, 1_000 ether);
        _assertReserves(100 ether, 400 ether);

        vm.startPrank(trader);
        tokenA.claim();
        assertTrue(tokenA.approve(address(tokenPair), 1 ether));
        uint256 quote = dex.previewSwapExactIn(tokenPair, address(tokenA), 1 ether);
        uint256 tokenBBefore = tokenB.balanceOf(trader);
        assertEq(dex.swapExactIn(tokenPair, address(tokenA), 1 ether, quote, block.timestamp), quote);
        vm.stopPrank();

        assertGt(quote, 0);
        assertEq(tokenB.balanceOf(trader), tokenBBefore + quote);
        _assertReserves(100 ether, 400 ether);
    }

    function _seed(uint256 amount0, uint256 amount1) internal {
        vm.prank(maker);
        dex.addLiquidity(pair, amount0, amount1, 0, block.timestamp);
    }

    function _fund(address account) private {
        vm.deal(account, 1_000 ether);
        vm.startPrank(account);
        wmon.deposit{value: 1_000 ether}();
        usd.claim();
        assertTrue(wmon.approve(address(pair), type(uint256).max));
        assertTrue(usd.approve(address(pair), type(uint256).max));
        vm.stopPrank();
    }

    function _assertReserves(uint256 expected0, uint256 expected1) private view {
        (uint256 actual0, uint256 actual1) = pair.getReserves();
        assertEq(actual0, expected0);
        assertEq(actual1, expected1);
    }
}

contract ShortTransferUSD is MockUSD {
    function _update(address from, address to, uint256 value) internal override {
        if (from != address(0) && to != address(0) && value > 0) {
            super._update(from, address(0), 1);
            super._update(from, to, value - 1);
        } else {
            super._update(from, to, value);
        }
    }
}
