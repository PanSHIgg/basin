# Basin — Two-Market AMM on Monad Testnet

Basin is a compact constant-product DEX demo built for Monad Testnet. It uses one router and one pair factory to serve two independent markets. Visitors can claim demo tokens, wrap MON, swap, and add or remove liquidity from either pool.

The Solidity implementation is independently written and uses Uniswap V2 only as a design reference. It does not copy Uniswap V2 contracts or tests. The frontend is built with React, Tailwind CSS, and ethers.js.

> Demo project only. It is not audited, and MockUSD, TokenA, and TokenB have no real value.

## Interface Preview

![WMON / MockUSD swap interface](assets/desktop-wmon-mockusd.png)

![TokenA / TokenB market](assets/desktop-tokena-tokenb.png)

<p align="center">
  <img src="assets/mobile-wallet-flow.png" width="390" alt="Mobile wallet and swap layout" />
</p>

## Live Monad Testnet Deployment

Network: Monad Testnet, chain ID `10143`
Official WMON: `0xFb8bf4c1CC7a94c73D209a149eA2AbEa852BC541`

| Contract | Address |
| --- | --- |
| DexRouter | `0xe8A4e110FebfDe40600fcfa3Cad24a2FaE77e7a8` |
| PairFactory | `0x2a3D94388BedDe90992d73c49E079209E4137782` |
| WMON / MockUSD Pair | `0x5f3cE5b5274d15d16e33CEBAF9D6f94Ff924FCA6` |
| TokenA / TokenB Pair | `0xc3D9E324b281E7321f974fCf2D615565611C8538` |
| MockUSD | `0x9598Df2b966A0E64cA788A84149356010164C4ea` |
| TokenA | `0xe02b6500041E3Fc0B97c7d2B958083C0825ee2fB` |
| TokenB | `0xFa1a9022670da21B2D192eF1F270Bd485bfeAde4` |

All seven project contracts were source-verified with Sourcify/MonadVision as `exact_match`. WMON is the canonical Monad contract and was not redeployed by this project.

Initial liquidity:

- `1 WMON / 40 MockUSD`
- `100 TokenA / 1,000 TokenB` — a `1:10` ratio

## Product Features

- Two independent constant-product markets behind one router
- Exact-input swaps with a `0.30%` fee retained by liquidity providers
- On-chain quotes, minimum-output checks, slippage tolerance, and deadlines
- First-deposit minimum liquidity lock and pro-rata LP redemption
- Exact token approvals to the relevant pair; the router never custodies user assets
- One-time faucets for MockUSD, TokenA, and TokenB
- WMON wrap and unwrap controls in the interface
- Market switcher, live reserves, spot price, LP supply, and explorer links

## Implementation Notes

`PairFactory` creates and indexes pairs. Each `ConstantProductPair` owns its reserves, LP token, fee-adjusted invariant check, and liquidity accounting. `DexRouter` is stateless: it validates the target pair, previews results, and enforces caller-selected minimums and deadlines without taking custody of tokens.

The pair reads balances before pulling exact input amounts. Direct donations therefore increase reserves but are not treated as the next trader's input. Transfer-tax and rebasing tokens are intentionally unsupported. Reserves are bounded to `uint112` arithmetic, and pool spot prices should not be consumed as an oracle.

Validation completed for this deployment:

- 18 Foundry tests passed, including multi-pool, duplicate-pair, router-binding, donation, slippage, deadline, and redemption coverage
- 128 invariant runs with 6,144 calls and zero reverts
- React production build passed
- Browser end-to-end tests covered real transactions in both pools plus a narrow mobile viewport
- A Monad fork rehearsal validated the exact deployment and seeding path before the testnet broadcast

## Run the Frontend

Use Node.js 22.12 or newer:

```bash
cd web
npm ci
npm run dev
```

Open the printed local URL, usually `http://127.0.0.1:5173/`. The included `web/public/deployment.json` already points to the live Monad Testnet deployment.

Connect a browser wallet and approve adding or switching to Monad Testnet if prompted. To try the demo:

1. Get test MON from the Monad faucet for gas.
2. Claim MockUSD, TokenA, or TokenB in **Test wallet**.
3. Wrap MON when trading the WMON market.
4. Select a market, then swap or open **Pool** to add and remove liquidity.

For a production build:

```bash
cd web
npm run build
```
