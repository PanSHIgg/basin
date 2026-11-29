import {
  BrowserProvider,
  Contract,
  Interface,
  JsonRpcProvider,
  MaxUint256,
  formatEther,
  getAddress,
  isError,
  parseEther,
} from "ethers";
import type { Eip1193Provider, JsonRpcSigner, TransactionResponse } from "ethers";

export const ZERO_ADDRESS = "0x0000000000000000000000000000000000000000";
export const FEE = "0.30%";
export const MONAD_CHAIN_ID = 10_143;
export const ANVIL_CHAIN_ID = 31_337;

const erc20Abi = [
  "function balanceOf(address) view returns (uint256)",
  "function totalSupply() view returns (uint256)",
  "function allowance(address,address) view returns (uint256)",
  "function approve(address,uint256) returns (bool)",
  "function decimals() view returns (uint8)",
  "function symbol() view returns (string)",
];
const tokenAbi = [
  ...erc20Abi,
  "function deposit() payable",
  "function withdraw(uint256)",
  "function hasClaimed(address) view returns (bool)",
  "function claim()",
  "error AlreadyClaimed()",
];
const pairAbi = [
  ...erc20Abi,
  "function token0() view returns (address)",
  "function token1() view returns (address)",
  "function router() view returns (address)",
  "function getReserves() view returns (uint256 reserve0, uint256 reserve1)",
];
const routerAbi = [
  "function previewSwapExactIn(address pair, address tokenIn, uint256 amountIn) view returns (uint256)",
  "function previewAddLiquidity(address pair, uint256 amount0Max, uint256 amount1Max) view returns (uint256 amount0, uint256 amount1, uint256 lpOut)",
  "function previewRemoveLiquidity(address pair, uint256 lpIn) view returns (uint256 amount0, uint256 amount1)",
  "function swapExactIn(address pair, address tokenIn, uint256 amountIn, uint256 minAmountOut, uint256 deadline) returns (uint256)",
  "function addLiquidity(address pair, uint256 amount0Max, uint256 amount1Max, uint256 minLpOut, uint256 deadline) returns (uint256 amount0, uint256 amount1, uint256 lpOut)",
  "function removeLiquidity(address pair, uint256 lpIn, uint256 amount0Min, uint256 amount1Min, uint256 deadline) returns (uint256 amount0, uint256 amount1)",
  "error DeadlineExpired(uint256 deadline)",
  "error InsufficientOutput(uint256 actual, uint256 minimum)",
  "error InsufficientLpOut(uint256 actual, uint256 minimum)",
  "error InsufficientWithdrawal(uint256 amount0, uint256 amount1)",
  "error InvalidPair(address pair)",
];
const factoryAbi = [
  "function router() view returns (address)",
  "function getPair(address,address) view returns (address)",
  "function allPairsLength() view returns (uint256)",
];

export type TokenConfig = {
  symbol: string;
  address: string;
  faucet?: boolean;
  wrappedNative?: boolean;
};
export type MarketConfig = {
  id: string;
  label: string;
  pair: string;
  tokens: [TokenConfig, TokenConfig];
};
export type Deployment = {
  chainId: number;
  chainName: string;
  rpcUrl: string;
  explorer?: string;
  nativeCurrency: { name: string; symbol: string; decimals: number };
  router: string;
  factory: string;
  markets: MarketConfig[];
};
export type Session = { deployment: Deployment; rpc: JsonRpcProvider; ready: boolean };
export type Market = {
  session: Session;
  config: MarketConfig;
  pair: Contract;
  router: Contract;
  factory: Contract;
  tokens: [Contract, Contract];
};

export type Pool = { reserves: [bigint, bigint]; supply: bigint };
export type Balances = { native: bigint; tokens: [bigint, bigint]; lp: bigint; claimed: [boolean, boolean] };
export type Wallet = { address: string; signer: JsonRpcSigner };
export type InjectedWallet = Eip1193Provider & {
  on?: (event: string, listener: () => void) => void;
  removeListener?: (event: string, listener: () => void) => void;
};

export type Order =
  | { kind: "swap"; tokenIn: 0 | 1; input: bigint }
  | { kind: "add"; caps: [bigint, bigint] }
  | { kind: "remove"; lp: bigint };

export type Quote =
  | { kind: "swap"; output: bigint }
  | { kind: "add"; amounts: [bigint, bigint]; lp: bigint }
  | { kind: "remove"; amounts: [bigint, bigint] };

export type Stage = (message: string, hash?: string) => void;

export function injectedWallet(): InjectedWallet | undefined {
  return (window as Window & { ethereum?: InjectedWallet }).ethereum;
}

function isLoopback(hostname: string) {
  return hostname === "127.0.0.1" || hostname === "localhost";
}

function configured(address: string) {
  return address !== ZERO_ADDRESS;
}

function normalizeToken(raw: Partial<TokenConfig>): TokenConfig {
  if (!raw.symbol || !raw.address) throw new Error("A market token is missing a symbol or address.");
  return {
    symbol: raw.symbol,
    address: getAddress(raw.address),
    faucet: Boolean(raw.faucet),
    wrappedNative: Boolean(raw.wrappedNative),
  };
}

function normalizeDeployment(raw: Partial<Deployment>): Deployment {
  if (!raw.chainId || ![MONAD_CHAIN_ID, ANVIL_CHAIN_ID].includes(raw.chainId)) {
    throw new Error("The deployment manifest is not for Monad Testnet or the local integration chain.");
  }
  if (!raw.chainName || !raw.rpcUrl || !raw.router || !raw.factory || !raw.nativeCurrency) {
    throw new Error("The deployment manifest is incomplete.");
  }
  const url = new URL(raw.rpcUrl);
  const secureRemote = url.protocol === "https:" && !isLoopback(url.hostname);
  const localHttp = url.protocol === "http:" && isLoopback(url.hostname);
  if ((!secureRemote && !localHttp) || url.username || url.password) throw new Error("The deployment RPC URL is not allowed.");
  return {
    chainId: raw.chainId,
    chainName: raw.chainName,
    rpcUrl: url.href,
    explorer: raw.explorer,
    nativeCurrency: raw.nativeCurrency,
    router: getAddress(raw.router),
    factory: getAddress(raw.factory),
    markets: (raw.markets ?? []).map((market) => {
      if (!market.id || !market.label || !market.pair || !market.tokens || market.tokens.length !== 2) {
        throw new Error("A market entry in the deployment manifest is incomplete.");
      }
      return {
        id: market.id,
        label: market.label,
        pair: getAddress(market.pair),
        tokens: [normalizeToken(market.tokens[0]), normalizeToken(market.tokens[1])],
      };
    }),
  };
}

function deploymentReady(deployment: Deployment) {
  return configured(deployment.router) && configured(deployment.factory) && deployment.markets.length > 0 &&
    deployment.markets.every((market) => configured(market.pair) && market.tokens.every((token) => configured(token.address)));
}

export async function openSession(signal: AbortSignal): Promise<Session> {
  const response = await fetch("/deployment.json", { cache: "no-store", signal });
  if (!response.ok) throw new Error("The deployment manifest is unavailable.");
  const deployment = normalizeDeployment(await response.json());
  const rpc = new JsonRpcProvider(deployment.rpcUrl, deployment.chainId, { cacheTimeout: -1, pollingInterval: 2_000 });
  try {
    const network = await rpc.getNetwork();
    if (network.chainId !== BigInt(deployment.chainId)) throw new Error(`The RPC is not serving ${deployment.chainName}.`);
    const ready = deploymentReady(deployment);
    if (ready) {
      const router = new Contract(deployment.router, routerAbi, rpc);
      const factory = new Contract(deployment.factory, factoryAbi, rpc);
      const codes = await Promise.all([
        rpc.getCode(deployment.router),
        rpc.getCode(deployment.factory),
        ...deployment.markets.flatMap((market) => [
          rpc.getCode(market.pair),
          rpc.getCode(market.tokens[0].address),
          rpc.getCode(market.tokens[1].address),
        ]),
      ]);
      if (codes.some((code) => code === "0x")) throw new Error("The deployment manifest points to contracts missing on this chain.");
      await Promise.all(deployment.markets.map(async (market) => {
        const pair = new Contract(market.pair, pairAbi, rpc);
        const [pairRouter, registered] = await Promise.all([
          pair.router() as Promise<string>,
          factory.getPair(market.tokens[0].address, market.tokens[1].address) as Promise<string>,
        ]);
        if (pairRouter !== deployment.router || registered !== market.pair) {
          throw new Error(`${market.label} is not registered to this router and factory.`);
        }
      }));
      void router;
    }
    return { deployment, rpc, ready };
  } catch (error) {
    rpc.destroy();
    throw error;
  }
}

export function makeMarket(session: Session, id: string): Market | null {
  if (!session.ready) return null;
  const config = session.deployment.markets.find((market) => market.id === id) ?? session.deployment.markets[0];
  if (!config) return null;
  return {
    session,
    config,
    pair: new Contract(config.pair, pairAbi, session.rpc),
    router: new Contract(session.deployment.router, routerAbi, session.rpc),
    factory: new Contract(session.deployment.factory, factoryAbi, session.rpc),
    tokens: [
      new Contract(config.tokens[0].address, tokenAbi, session.rpc),
      new Contract(config.tokens[1].address, tokenAbi, session.rpc),
    ],
  };
}

export async function readMarket(market: Market, owner?: string) {
  const [pool, balances] = await Promise.all([
    Promise.all([
      market.pair.getReserves() as Promise<[bigint, bigint]>,
      market.pair.totalSupply() as Promise<bigint>,
    ]).then(([reserves, supply]): Pool => ({ reserves, supply })),
    owner
      ? Promise.all([
          market.session.rpc.getBalance(owner),
          market.tokens[0].balanceOf(owner) as Promise<bigint>,
          market.tokens[1].balanceOf(owner) as Promise<bigint>,
          market.pair.balanceOf(owner) as Promise<bigint>,
          market.config.tokens[0].faucet ? market.tokens[0].hasClaimed(owner) as Promise<boolean> : Promise.resolve(false),
          market.config.tokens[1].faucet ? market.tokens[1].hasClaimed(owner) as Promise<boolean> : Promise.resolve(false),
        ]).then(([native, token0, token1, lp, claimed0, claimed1]): Balances => ({
          native,
          tokens: [token0, token1],
          lp,
          claimed: [claimed0, claimed1],
        }))
      : Promise.resolve(null),
  ]);
  return { pool, balances };
}

type RpcError = { code?: number; data?: { originalError?: RpcError } };

function hasRpcCode(error: unknown, code: number) {
  const rpc = error as (RpcError & { error?: RpcError }) | null;
  return [rpc, rpc?.data?.originalError, rpc?.error, rpc?.error?.data?.originalError]
    .some((candidate) => candidate?.code === code);
}

export async function connectWallet(session: Session): Promise<Wallet> {
  const injected = injectedWallet();
  if (!injected) throw new Error("No browser wallet detected. Install or enable a wallet extension.");
  const { deployment } = session;
  const chainId = `0x${deployment.chainId.toString(16)}`;
  const accounts = await injected.request({ method: "eth_accounts" }) as string[];
  if (!accounts.length) {
    try {
      await injected.request({ method: "eth_requestAccounts" });
    } catch (error) {
      if (hasRpcCode(error, -32002)) throw new Error("Open your wallet to finish the pending connection request.");
      throw error;
    }
  }
  if (Number(await injected.request({ method: "eth_chainId" })) !== deployment.chainId) {
    try {
      await injected.request({ method: "wallet_switchEthereumChain", params: [{ chainId }] });
    } catch (error) {
      if (!hasRpcCode(error, 4902)) throw error;
      await injected.request({
        method: "wallet_addEthereumChain",
        params: [{
          chainId,
          chainName: deployment.chainName,
          rpcUrls: [deployment.rpcUrl],
          nativeCurrency: deployment.nativeCurrency,
          ...(deployment.explorer ? { blockExplorerUrls: [deployment.explorer] } : {}),
        }],
      });
      await injected.request({ method: "wallet_switchEthereumChain", params: [{ chainId }] });
    }
  }
  const provider = new BrowserProvider(injected, deployment.chainId, { pollingInterval: 2_000 });
  try {
    const signer = await provider.getSigner();
    return { address: await signer.getAddress(), signer };
  } catch (error) {
    provider.destroy();
    throw error;
  }
}

export async function assertWallet(session: Session, market: Market | null, wallet: Wallet) {
  const provider = wallet.signer.provider;
  if ((await provider.getNetwork()).chainId !== BigInt(session.deployment.chainId)) {
    throw new Error(`Reconnect your wallet to ${session.deployment.chainName}.`);
  }
  if (!market) return;
  try {
    const factory = new Contract(session.deployment.factory, factoryAbi, provider);
    const registered = await factory.getPair(
      market.config.tokens[0].address,
      market.config.tokens[1].address,
    ) as string;
    if (registered !== market.config.pair) throw new Error("wrong-deployment");
  } catch (error) {
    if (error instanceof Error && error.message === "wrong-deployment") {
      throw new Error("Your wallet RPC does not see this market deployment.");
    }
    throw new Error("The browser wallet cannot read the selected market. Check its network RPC and retry.", { cause: error });
  }
}

export async function preview(market: Market, order: Order): Promise<Quote> {
  const pair = market.config.pair;
  switch (order.kind) {
    case "swap": {
      const output: bigint = await market.router.previewSwapExactIn(
        pair,
        market.config.tokens[order.tokenIn].address,
        order.input,
      );
      return { kind: "swap", output };
    }
    case "add": {
      const [amount0, amount1, lp] = await market.router.previewAddLiquidity(pair, order.caps[0], order.caps[1]) as [bigint, bigint, bigint];
      return { kind: "add", amounts: [amount0, amount1], lp };
    }
    case "remove": {
      const [amount0, amount1] = await market.router.previewRemoveLiquidity(pair, order.lp) as [bigint, bigint];
      return { kind: "remove", amounts: [amount0, amount1] };
    }
  }
}

export function minimum(amount: bigint, bps: number) {
  const floor = amount * BigInt(10_000 - bps) / 10_000n;
  return floor === 0n && amount > 0n ? 1n : floor;
}

export async function confirm(transaction: Promise<TransactionResponse>, stage: Stage, label: string) {
  stage(label);
  const response = await transaction;
  stage("Waiting for confirmation", response.hash);
  await response.wait(1);
  return response.hash;
}

async function approve(market: Market, wallet: Wallet, tokenIndex: 0 | 1, amount: bigint, stage: Stage) {
  const allowance: bigint = await market.tokens[tokenIndex].allowance(wallet.address, market.config.pair);
  if (allowance < amount) {
    const token = market.tokens[tokenIndex].connect(wallet.signer) as Contract;
    await confirm(token.approve(market.config.pair, amount), stage, `Approve ${market.config.tokens[tokenIndex].symbol}`);
  }
}

export async function execute(
  market: Market, wallet: Wallet, order: Order, quote: Quote, bps: number, stage: Stage,
) {
  const router = market.router.connect(wallet.signer) as Contract;
  const block = await market.session.rpc.getBlock("latest");
  if (!block) throw new Error("Could not read the latest block.");
  const deadline = block.timestamp + 15 * 60;
  const pair = market.config.pair;
  if (order.kind === "swap" && quote.kind === "swap") {
    await approve(market, wallet, order.tokenIn, order.input, stage);
    return confirm(router.swapExactIn(
      pair,
      market.config.tokens[order.tokenIn].address,
      order.input,
      minimum(quote.output, bps),
      deadline,
    ), stage, "Submit swap");
  }
  if (order.kind === "add" && quote.kind === "add") {
    await approve(market, wallet, 0, quote.amounts[0], stage);
    await approve(market, wallet, 1, quote.amounts[1], stage);
    return confirm(router.addLiquidity(
      pair,
      order.caps[0],
      order.caps[1],
      minimum(quote.lp, bps),
      deadline,
    ), stage, "Add liquidity");
  }
  if (order.kind === "remove" && quote.kind === "remove") {
    return confirm(router.removeLiquidity(
      pair,
      order.lp,
      minimum(quote.amounts[0], bps),
      minimum(quote.amounts[1], bps),
      deadline,
    ), stage, "Remove liquidity");
  }
  throw new Error("Refresh the quote and try again.");
}

export function amountFromInput(input: string): bigint | null {
  if (!/^(?:\d+\.?\d{0,18}|\.\d{1,18})$/.test(input)) return null;
  const amount = parseEther(input);
  return amount > 0n && amount <= MaxUint256 ? amount : null;
}

export function editable(amount: bigint) {
  return formatEther(amount).replace(/\.0$/, "");
}

export function numberLabel(amount: bigint | undefined, decimals = 4): string {
  if (amount === undefined) return "-";
  const [whole, fraction] = formatEther(amount).split(".");
  const grouped = whole.replace(/\B(?=(\d{3})+(?!\d))/g, ",");
  const short = fraction.slice(0, decimals).replace(/0+$/, "");
  if (whole === "0" && !short && amount > 0n) return `<0.${"0".repeat(decimals - 1)}1`;
  return short ? `${grouped}.${short}` : grouped;
}

export function shortAddress(value: string) {
  return `${value.slice(0, 6)}...${value.slice(-4)}`;
}

export function explorerTx(deployment: Deployment, hash: string) {
  return deployment.explorer ? `${deployment.explorer.replace(/\/$/, "")}/tx/${hash}` : undefined;
}

export function explorerAddress(deployment: Deployment, address: string) {
  return deployment.explorer ? `${deployment.explorer.replace(/\/$/, "")}/address/${address}` : undefined;
}

const revertText: Record<string, string> = {
  AlreadyClaimed: "This wallet has already claimed that test token.",
  DeadlineExpired: "The order expired. Get a fresh quote and try again.",
  DustAmount: "The amount is too small for this pool.",
  InsufficientLiquidity: "There is not enough liquidity for this order.",
  InsufficientLpOut: "The pool moved past your minimum LP output. Review the new quote.",
  InsufficientOutput: "The pool moved past your slippage limit. Review the new quote.",
  InsufficientWithdrawal: "The pool moved past your withdrawal minimums. Review the new quote.",
  InvalidPair: "This pair is not registered to the selected router.",
  PoolNotInitialized: "This pool has not been seeded yet.",
  ReserveLimit: "This order exceeds the pool's reserve limit.",
};
const errors = [new Interface(routerAbi), new Interface(tokenAbi)];

export function errorText(error: unknown): string {
  if (isError(error, "ACTION_REJECTED") || hasRpcCode(error, 4001)) {
    return "The wallet request was declined.";
  }
  if (isError(error, "CALL_EXCEPTION")) {
    if (error.data && error.data.length >= 10) {
      for (const abi of errors) {
        try {
          const name = abi.parseError(error.data)?.name;
          if (name && revertText[name]) return revertText[name];
        } catch {
          // Some wallet RPCs return truncated revert data.
        }
      }
    }
    return "The transaction did not go through. Check balances and refresh the quote.";
  }
  if (isError(error, "INSUFFICIENT_FUNDS")) return "Not enough native tokens to cover the transaction and gas.";
  if (error instanceof Error) return ("shortMessage" in error ? String(error.shortMessage) : error.message).slice(0, 200);
  return "The network request failed. Try again.";
}
