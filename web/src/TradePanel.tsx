import { ArrowDownUp, ArrowRight, CircleHelp } from "lucide-react";
import { useEffect, useMemo, useState } from "react";
import { FEE, amountFromInput, execute, minimum, numberLabel } from "./chain";
import type { Order } from "./chain";
import { usePreview } from "./useDex";
import type { DexState } from "./useDex";
import { AmountField } from "./ui";

type Mode = "swap" | "add" | "remove";
const SLIPPAGE = [10, 50, 100] as const;
const UNIT = 10n ** 18n;

export function TradePanel({ dex, connect }: { dex: DexState; connect: () => void }) {
  const [mode, setMode] = useState<Mode>("swap");
  const [tokenIn, setTokenIn] = useState<0 | 1>(0);
  const [sell, setSell] = useState("1");
  const [cap0, setCap0] = useState("");
  const [cap1, setCap1] = useState("");
  const [lp, setLp] = useState("");
  const [bps, setBps] = useState<number>(50);
  const { market, pool, wallet, balances, busy, chainError, revision } = dex;
  const tokenOut = tokenIn === 0 ? 1 : 0;
  const tokens = market?.config.tokens;

  useEffect(() => {
    setMode("swap");
    setTokenIn(0);
    setSell("1");
    setCap0("");
    setCap1("");
    setLp("");
  }, [market?.config.id]);

  const order = useMemo<Order | null>(() => {
    if (!market) return null;
    if (mode === "swap") {
      const input = amountFromInput(sell);
      return input === null ? null : { kind: "swap", tokenIn, input };
    }
    if (mode === "add") {
      const amount0 = amountFromInput(cap0);
      const amount1 = amountFromInput(cap1);
      return amount0 === null || amount1 === null ? null : { kind: "add", caps: [amount0, amount1] };
    }
    const amount = amountFromInput(lp);
    return amount === null ? null : { kind: "remove", lp: amount };
  }, [cap0, cap1, lp, market, mode, sell, tokenIn]);

  const { quote, error, loading } = usePreview(market, pool, order, revision);
  const qSwap = quote?.kind === "swap" && order?.kind === "swap" ? quote : null;
  const qAdd = quote?.kind === "add" ? quote : null;
  const qRemove = quote?.kind === "remove" ? quote : null;
  const problem = (() => {
    if (!order || !quote || !balances) return "";
    if (order.kind === "swap" && order.input > balances.tokens[order.tokenIn]) return `Not enough ${tokens?.[order.tokenIn].symbol}`;
    if (qAdd && (qAdd.amounts[0] > balances.tokens[0] || qAdd.amounts[1] > balances.tokens[1])) return "Not enough tokens to add";
    if (order.kind === "remove" && order.lp > balances.lp) return "Not enough LP shares";
    return "";
  })();

  if (!market || !tokens) {
    return (
      <section className="trade-panel" aria-labelledby="trade-title">
        <div className="panel-heading">
          <h1 id="trade-title">Swap</h1>
        </div>
        <div className="empty-deployment">
          <strong>Waiting for the Monad Testnet deployment.</strong>
          <p>The interface is configured for both markets, but the router, factory, and pair addresses have not been published yet.</p>
        </div>
      </section>
    );
  }

  const tradeLabel = mode === "swap" ? `Swap ${tokens[tokenIn].symbol}` : mode === "add" ? "Add liquidity" : "Remove liquidity";
  const buttonLabel = chainError ? "Network unavailable"
    : busy ? "Transaction in progress"
    : !pool ? "Reading market"
    : !wallet ? "Connect wallet"
    : !balances ? "Reading balances"
    : !order ? "Enter an amount"
    : loading ? "Getting quote"
    : !quote ? "Quote unavailable"
    : problem || tradeLabel;
  const disabled = Boolean(chainError || busy || !pool || (wallet && (!balances || !order || !quote || problem)));
  const minSwap = qSwap ? `${numberLabel(minimum(qSwap.output, bps), 6)} ${tokens[tokenOut].symbol}` : "-";
  const rate = qSwap && order?.kind === "swap"
    ? `1 ${tokens[tokenIn].symbol} = ${numberLabel(qSwap.output * UNIT / order.input)} ${tokens[tokenOut].symbol}`
    : "-";

  async function submit() {
    if (!wallet) return connect();
    if (!market || !order || !quote || problem || disabled) return;
    const success = mode === "swap" ? "Swap confirmed" : mode === "add" ? "Liquidity added" : "Liquidity removed";
    await dex.transact(success, (current, signer, stage) => execute(current, signer, order, quote, bps, stage));
  }

  return (
    <section className="trade-panel" aria-labelledby="trade-title">
      <div className="panel-heading">
        <div className="panel-tabs" role="group" aria-label="Trade action">
          <button type="button" aria-pressed={mode === "swap"} onClick={() => setMode("swap")}>Swap</button>
          <button type="button" aria-pressed={mode !== "swap"} onClick={() => { if (mode === "swap") setMode("add"); }}>Pool</button>
        </div>
        <h1 id="trade-title" className="sr-only">Trade</h1>
      </div>

      <form className="trade-form" onSubmit={(event) => { event.preventDefault(); void submit(); }}>
        {mode !== "swap" && (
          <div className="segmented liquidity-modes" role="group" aria-label="Liquidity action">
            <button type="button" aria-pressed={mode === "add"} onClick={() => setMode("add")}>Add</button>
            <button type="button" aria-pressed={mode === "remove"} onClick={() => setMode("remove")}>Remove</button>
          </div>
        )}

        {mode === "swap" ? (
          <div className="swap-fields">
            <AmountField id="sell" label="Sell" symbol={tokens[tokenIn].symbol} value={sell} onChange={setSell} balance={balances?.tokens[tokenIn]} />
            <button
              type="button"
              className="flip-button"
              aria-label="Reverse swap direction"
              onClick={() => setTokenIn(tokenOut)}
            >
              <ArrowDownUp size={18} aria-hidden="true" />
            </button>
            <AmountField
              id="buy"
              label="Buy"
              symbol={tokens[tokenOut].symbol}
              balance={balances?.tokens[tokenOut]}
              output={qSwap ? numberLabel(qSwap.output, 6) : loading ? "..." : "0"}
            />
          </div>
        ) : mode === "add" ? (
          <div className="liquidity-fields">
            <AmountField id="cap-0" label={`${tokens[0].symbol} maximum`} symbol={tokens[0].symbol} value={cap0} onChange={setCap0} balance={balances?.tokens[0]} />
            <AmountField id="cap-1" label={`${tokens[1].symbol} maximum`} symbol={tokens[1].symbol} value={cap1} onChange={setCap1} balance={balances?.tokens[1]} />
          </div>
        ) : (
          <AmountField id="lp" label="LP shares to burn" symbol="LP" value={lp} onChange={setLp} balance={balances?.lp} />
        )}

        <div className="quote-details">
          <div className="quote-line quote-line-controls">
            <span className="slippage-label" title="Maximum adverse price movement allowed before the transaction reverts.">
              Max slippage <CircleHelp size={14} aria-hidden="true" />
            </span>
            <div className="segmented" role="group" aria-label="Slippage tolerance">
              {SLIPPAGE.map((preset) => (
                <button key={preset} type="button" aria-pressed={bps === preset} onClick={() => setBps(preset)}>
                  {preset / 100}%
                </button>
              ))}
            </div>
          </div>
          <dl className="quote-metrics">
            {mode === "swap" ? (
              <>
                <div className="quote-line"><dt>Rate</dt><dd>{rate}</dd></div>
                <div className="quote-line"><dt>Minimum received</dt><dd>{minSwap}</dd></div>
                <div className="quote-line"><dt>LP fee</dt><dd>{FEE}</dd></div>
              </>
            ) : mode === "add" ? (
              <>
                <div className="quote-line"><dt>Pool will use</dt><dd>{qAdd ? `${numberLabel(qAdd.amounts[0])} ${tokens[0].symbol} + ${numberLabel(qAdd.amounts[1])} ${tokens[1].symbol}` : "-"}</dd></div>
                <div className="quote-line"><dt>LP received</dt><dd>{qAdd ? numberLabel(qAdd.lp) : "-"}</dd></div>
                <div className="quote-line"><dt>Minimum LP</dt><dd>{qAdd ? numberLabel(minimum(qAdd.lp, bps)) : "-"}</dd></div>
              </>
            ) : (
              <>
                <div className="quote-line"><dt>{tokens[0].symbol} received</dt><dd>{numberLabel(qRemove?.amounts[0])}</dd></div>
                <div className="quote-line"><dt>{tokens[1].symbol} received</dt><dd>{numberLabel(qRemove?.amounts[1])}</dd></div>
                <div className="quote-line"><dt>Minimum received</dt><dd>{qRemove ? `${numberLabel(minimum(qRemove.amounts[0], bps))} + ${numberLabel(minimum(qRemove.amounts[1], bps))}` : "-"}</dd></div>
              </>
            )}
          </dl>
          {error && <p className="quote-error" role="status">{error}</p>}
        </div>

        <button className="primary-button trade-submit" type="submit" disabled={disabled}>
          <span>{buttonLabel}</span><ArrowRight size={19} aria-hidden="true" />
        </button>
      </form>
    </section>
  );
}
