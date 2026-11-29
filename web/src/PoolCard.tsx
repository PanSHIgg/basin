import { MoveUpRight } from "lucide-react";
import { explorerAddress, numberLabel, shortAddress } from "./chain";
import type { DexState } from "./useDex";
import { Token } from "./ui";

const UNIT = 10n ** 18n;

export function MarketStats({ dex }: { dex: DexState }) {
  const { market, pool, deployment, chainError } = dex;
  if (!market || !deployment) return null;
  const [reserve0, reserve1] = pool?.reserves ?? [undefined, undefined];
  const spot = reserve0 && reserve0 > 0n && reserve1 !== undefined ? reserve1 * UNIT / reserve0 : undefined;
  const pairLink = explorerAddress(deployment, market.config.pair);

  return (
    <section className="market-stats" aria-label={`${market.config.label} market statistics`}>
      <div className="stats-heading">
        <h2>Market</h2>
        <span className={chainError ? "status-dot status-offline" : "status-dot"}>{chainError ? "Offline" : "Live"}</span>
      </div>
      <dl className="stats-list">
        <div>
          <dt><Token symbol={market.config.tokens[0].symbol} /></dt>
          <dd data-testid="reserve-0">{numberLabel(reserve0, 4)}</dd>
        </div>
        <div>
          <dt><Token symbol={market.config.tokens[1].symbol} /></dt>
          <dd data-testid="reserve-1">{numberLabel(reserve1, 4)}</dd>
        </div>
        <div>
          <dt>Spot price</dt>
          <dd>{spot === undefined ? "-" : `${numberLabel(spot, 4)} ${market.config.tokens[1].symbol} / ${market.config.tokens[0].symbol}`}</dd>
        </div>
        <div>
          <dt>LP supply</dt>
          <dd>{numberLabel(pool?.supply, 4)}</dd>
        </div>
      </dl>
      {pairLink && (
        <a className="contract-link" href={pairLink} target="_blank" rel="noreferrer">
          Pair {shortAddress(market.config.pair)} <MoveUpRight size={14} aria-hidden="true" />
        </a>
      )}
    </section>
  );
}
