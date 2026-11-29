// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {Test} from "forge-std/Test.sol";
import {ConstantProductPair} from "../src/ConstantProductPair.sol";
import {DexRouter} from "../src/DexRouter.sol";
import {MockUSD} from "../src/MockUSD.sol";
import {PairFactory} from "../src/PairFactory.sol";
import {MockWMON} from "./mocks/MockWMON.sol";

contract PoolHandler is Test {
    uint256 private constant MIN_TRADE = 0.001 ether;

    DexRouter private immutable dex;
    ConstantProductPair private immutable pair;
    MockWMON private immutable wmon;
    MockUSD private immutable usd;
    address[3] public actors;

    constructor(DexRouter dex_, ConstantProductPair pair_, MockWMON wmon_, MockUSD usd_, address[3] memory actors_) {
        dex = dex_;
        pair = pair_;
        wmon = wmon_;
        usd = usd_;
        actors = actors_;
    }

    function swap(uint8 index, bool zeroForOne, uint96 raw) external {
        address account = actors[index % actors.length];
        (uint256 reserve0, uint256 reserve1) = pair.getReserves();
        uint256 maxInput = zeroForOne
            ? Math.min(wmon.balanceOf(account), reserve0 / 8)
            : Math.min(usd.balanceOf(account), reserve1 / 8);
        if (maxInput < MIN_TRADE) return;

        address tokenIn = zeroForOne ? address(wmon) : address(usd);
        uint256 amount = _bound(raw, MIN_TRADE, maxInput);
        uint256 quote = dex.previewSwapExactIn(pair, tokenIn, amount);
        vm.prank(account);
        assertEq(dex.swapExactIn(pair, tokenIn, amount, quote, block.timestamp), quote);

        (uint256 after0, uint256 after1) = pair.getReserves();
        assertGe(after0 * after1, reserve0 * reserve1);
    }

    function add(uint8 index, uint96 raw0, uint96 raw1) external {
        address account = actors[index % actors.length];
        (uint256 reserve0, uint256 reserve1) = pair.getReserves();
        uint256 cap0 = Math.min(wmon.balanceOf(account), reserve0 / 4);
        uint256 cap1 = Math.min(usd.balanceOf(account), reserve1 / 4);
        if (cap0 < MIN_TRADE || cap1 < MIN_TRADE) return;

        uint256 max0 = _bound(raw0, MIN_TRADE, cap0);
        uint256 max1 = _bound(raw1, MIN_TRADE, cap1);
        (,, uint256 minLp) = dex.previewAddLiquidity(pair, max0, max1);
        vm.prank(account);
        dex.addLiquidity(pair, max0, max1, minLp, block.timestamp);
    }

    function remove(uint8 index, uint96 raw) external {
        address account = actors[index % actors.length];
        uint256 available = pair.balanceOf(account);
        if (available < MIN_TRADE) return;

        uint256 lpIn = _bound(raw, MIN_TRADE, available);
        (uint256 min0, uint256 min1) = dex.previewRemoveLiquidity(pair, lpIn);
        vm.prank(account);
        dex.removeLiquidity(pair, lpIn, min0, min1, block.timestamp);
    }

    function transferLp(uint8 index, uint96 raw) external {
        uint256 fromIndex = index % actors.length;
        address from = actors[fromIndex];
        uint256 available = pair.balanceOf(from);
        if (available == 0) return;

        uint256 amount = _bound(raw, 1, available);
        vm.prank(from);
        assertTrue(pair.transfer(actors[(fromIndex + 1) % actors.length], amount));
    }
}

contract SinglePoolInvariantTest is Test {
    DexRouter internal dex;
    PairFactory internal factory;
    ConstantProductPair internal pair;
    MockWMON internal wmon;
    MockUSD internal usd;
    PoolHandler internal handler;
    address internal anchor;

    function setUp() public {
        wmon = new MockWMON();
        usd = new MockUSD();
        dex = new DexRouter();
        factory = new PairFactory(address(dex));
        pair = factory.createPair(wmon, usd);
        anchor = makeAddr("anchor");
        _fund(anchor);
        vm.prank(anchor);
        dex.addLiquidity(pair, 100 ether, 4_000 ether, 0, block.timestamp);

        address[3] memory accounts = [makeAddr("alice"), makeAddr("bob"), makeAddr("carol")];
        for (uint256 i; i < accounts.length; ++i) {
            _fund(accounts[i]);
        }
        handler = new PoolHandler(dex, pair, wmon, usd, accounts);
        bytes4[] memory selectors = new bytes4[](4);
        selectors[0] = handler.swap.selector;
        selectors[1] = handler.add.selector;
        selectors[2] = handler.remove.selector;
        selectors[3] = handler.transferLp.selector;
        targetContract(address(handler));
        targetSelector(FuzzSelector({addr: address(handler), selectors: selectors}));
    }

    function invariant_LpSupplyReconcilesToBalancesAndLock() public view {
        uint256 locked = pair.balanceOf(address(pair));
        assertEq(locked, 1_000);
        uint256 expectedSupply = locked + pair.balanceOf(anchor);
        for (uint256 i; i < 3; ++i) {
            expectedSupply += pair.balanceOf(handler.actors(i));
        }
        assertEq(pair.totalSupply(), expectedSupply);
    }

    function invariant_RouterDoesNotCustodyPoolAssets() public view {
        assertEq(wmon.balanceOf(address(dex)), 0);
        assertEq(usd.balanceOf(address(dex)), 0);
        assertEq(pair.balanceOf(address(dex)), 0);
    }

    function _fund(address account) private {
        vm.deal(account, 250 ether);
        vm.startPrank(account);
        wmon.deposit{value: 250 ether}();
        usd.claim();
        assertTrue(wmon.approve(address(pair), type(uint256).max));
        assertTrue(usd.approve(address(pair), type(uint256).max));
        vm.stopPrank();
    }
}
