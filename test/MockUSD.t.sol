// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {DemoToken} from "../src/DemoToken.sol";
import {MockUSD} from "../src/MockUSD.sol";

contract MockUSDTest is Test {
    function testClaimOncePerAddress() public {
        MockUSD token = new MockUSD();
        address alice = makeAddr("alice");
        address bob = makeAddr("bob");

        vm.prank(alice);
        token.claim();
        assertTrue(token.hasClaimed(alice));
        assertEq(token.balanceOf(alice), 10_000 ether);

        vm.expectRevert(DemoToken.AlreadyClaimed.selector);
        vm.prank(alice);
        token.claim();

        vm.prank(bob);
        token.claim();
        assertEq(token.balanceOf(bob), 10_000 ether);
        assertEq(token.totalSupply(), 20_000 ether);
        assertEq(token.decimals(), 18);
    }
}
