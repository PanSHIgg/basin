import { useState } from "react";
import { amountFromInput, confirm, numberLabel } from "./chain";
import type { Contract } from "ethers";
import type { DexState } from "./useDex";

export function WalletTools({ dex }: { dex: DexState }) {
  const [amount, setAmount] = useState("1");
  const input = amountFromInput(amount);
  const { market, balances, busy, chainError, wallet } = dex;
  if (!market) return null;

  const faucetIndexes = [0, 1].filter((index) => market.config.tokens[index].faucet) as Array<0 | 1>;
  const wrapIndex = market.config.tokens.findIndex((token) => token.wrappedNative);
  const nativeSymbol = dex.deployment?.nativeCurrency.symbol ?? "MON";
  const blocked = busy || Boolean(chainError) || !wallet || !balances;

  function claim(tokenIndex: 0 | 1) {
    if (!market) return;
    void dex.transact(`${market.config.tokens[tokenIndex].symbol} claimed`, (current, signer, stage) => {
      const token = current.tokens[tokenIndex].connect(signer.signer) as Contract;
      return confirm(token.claim(), stage, `Claim ${current.config.tokens[tokenIndex].symbol}`);
    });
  }

  function wrap(unwrap: boolean) {
    if (!market || input === null || wrapIndex < 0) return;
    const index = wrapIndex as 0 | 1;
    void dex.transact(unwrap ? "Unwrap confirmed" : "Wrap confirmed", (current, signer, stage) => {
      const token = current.tokens[index].connect(signer.signer) as Contract;
      return unwrap
        ? confirm(token.withdraw(input), stage, `Unwrap ${current.config.tokens[index].symbol}`)
        : confirm(token.deposit({ value: input }), stage, `Wrap ${nativeSymbol}`);
    });
  }

  return (
    <section className="utility-card" aria-labelledby="wallet-tools-title">
      <div className="utility-header">
        <h2 id="wallet-tools-title">Test wallet</h2>
        <span>{balances ? `${numberLabel(balances.native)} ${nativeSymbol}` : wallet ? "Reading balances" : "Connect to use test tokens"}</span>
      </div>
      <div className="utility-content">
        {faucetIndexes.length > 0 && (
          <div className="utility-row">
            <div>
              <strong>Token faucet</strong>
              <p>Claim 10,000 demo units once per token.</p>
            </div>
            <div className="utility-actions">
              {faucetIndexes.map((index) => (
                <button
                  key={market.config.tokens[index].symbol}
                  className="secondary-button"
                  type="button"
                  disabled={blocked || balances.claimed[index]}
                  onClick={() => claim(index)}
                >
                  {balances?.claimed[index] ? `${market.config.tokens[index].symbol} claimed` : `Claim ${market.config.tokens[index].symbol}`}
                </button>
              ))}
            </div>
          </div>
        )}
        {wrapIndex >= 0 && (
          <div className="utility-row">
            <div>
              <strong>Wrap {nativeSymbol}</strong>
              <p>Convert native gas tokens to the ERC-20 pool asset.</p>
            </div>
            <div className="wrap-controls">
              <input
                aria-label={`${nativeSymbol} amount`}
                type="text"
                inputMode="decimal"
                autoComplete="off"
                spellCheck={false}
                maxLength={80}
                value={amount}
                onChange={(event) => setAmount(event.target.value)}
              />
              <button
                className="secondary-button"
                type="button"
                disabled={blocked || input === null || input >= balances.native}
                onClick={() => wrap(false)}
              >
                Wrap
              </button>
              <button
                className="secondary-button"
                type="button"
                disabled={blocked || input === null || input > balances.tokens[wrapIndex]}
                onClick={() => wrap(true)}
              >
                Unwrap
              </button>
            </div>
          </div>
        )}
      </div>
    </section>
  );
}
