import { editable, numberLabel } from "./chain";

export function Token({ symbol }: { symbol: string }) {
  const initial = symbol.toLowerCase().startsWith("token") && symbol.length > 5 ? symbol.slice(-1) : symbol.slice(0, 1);
  return (
    <span className="token-badge">
      <span className={`token-icon token-${symbol.toLowerCase()}`} aria-hidden="true">
        {initial}
      </span>
      {symbol}
    </span>
  );
}

type AmountFieldProps = {
  id: string;
  label: string;
  symbol: string;
  balance?: bigint;
} & (
  | { value: string; onChange: (value: string) => void; output?: never }
  | { output: string; value?: never; onChange?: never }
);

export function AmountField({ id, label, symbol, balance, value, onChange, output }: AmountFieldProps) {
  return (
    <div className="amount-field">
      <div className="amount-topline">
        <label className="field-label" htmlFor={id}>{label}</label>
        <div className="balance-line">
          {balance !== undefined && (
            <span className="wallet-balance" title={editable(balance)}>
              Balance: {numberLabel(balance)}
            </span>
          )}
          {onChange && balance !== undefined && balance > 0n && (
            <button className="max-button" type="button" aria-label={`Max ${symbol}`} onClick={() => onChange(editable(balance))}>
              Max
            </button>
          )}
        </div>
      </div>
      <div className="amount-input-row">
        {onChange ? (
          <input
            className="amount-value"
            id={id}
            type="text"
            inputMode="decimal"
            autoComplete="off"
            autoCapitalize="none"
            spellCheck={false}
            maxLength={80}
            enterKeyHint="done"
            placeholder="0"
            value={value}
            onChange={(event) => onChange(event.target.value)}
          />
        ) : (
          <output id={id} className="amount-value amount-output" title={output}>{output}</output>
        )}
        <Token symbol={symbol} />
      </div>
    </div>
  );
}
