// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ConstantProductPair} from "./ConstantProductPair.sol";

contract PairFactory {
    error InvalidRouter();
    error InvalidTokenPair();
    error PairExists();

    event PairCreated(address indexed token0, address indexed token1, address pair, uint256 pairIndex);

    address public immutable router;
    mapping(address token0 => mapping(address token1 => address pair)) public getPair;
    address[] public allPairs;

    constructor(address router_) {
        if (router_ == address(0) || router_.code.length == 0) revert InvalidRouter();
        router = router_;
    }

    function createPair(IERC20 token0, IERC20 token1) external returns (ConstantProductPair pair) {
        if (token0 == token1 || address(token0).code.length == 0 || address(token1).code.length == 0) {
            revert InvalidTokenPair();
        }
        if (
            getPair[address(token0)][address(token1)] != address(0)
                || getPair[address(token1)][address(token0)] != address(0)
        ) {
            revert PairExists();
        }
        pair = new ConstantProductPair(token0, token1, router);
        getPair[address(token0)][address(token1)] = address(pair);
        getPair[address(token1)][address(token0)] = address(pair);
        allPairs.push(address(pair));
        emit PairCreated(address(token0), address(token1), address(pair), allPairs.length - 1);
    }

    function allPairsLength() external view returns (uint256) {
        return allPairs.length;
    }
}
