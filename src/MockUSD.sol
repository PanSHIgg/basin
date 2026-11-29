// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {DemoToken} from "./DemoToken.sol";

contract MockUSD is DemoToken {
    constructor() DemoToken("Mock USD", "MockUSD") {}
}
