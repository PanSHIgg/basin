// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract DemoToken is ERC20 {
    error AlreadyClaimed();

    uint256 public constant CLAIM_AMOUNT = 10_000 ether;
    mapping(address account => bool claimed) public hasClaimed;

    constructor(string memory name_, string memory symbol_) ERC20(name_, symbol_) {}

    function claim() external {
        if (hasClaimed[msg.sender]) revert AlreadyClaimed();
        hasClaimed[msg.sender] = true;
        _mint(msg.sender, CLAIM_AMOUNT);
    }
}
