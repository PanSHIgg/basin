import { ArrowRight, Check, CircleAlert, LoaderCircle, MoveUpRight, Unplug, WalletMinimal, X } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { explorerTx, injectedWallet, shortAddress } from "./chain";
import { MarketStats } from "./PoolCard";
import { TradePanel } from "./TradePanel";
import { WalletTools } from "./WalletTools";
import { useDex } from "./useDex";
import type { DexState, Notice } from "./useDex";

function WalletDialog({ dex, close }: { dex: DexState; close: () => void }) {
  const dialog = useRef<HTMLDialogElement>(null);
  const browserDetected = Boolean(injectedWallet());
  useEffect(() => {
    const element = dialog.current;
    element?.showModal();
    return () => element?.close();
  }, []);

  return (
    <dialog
      ref={dialog}
      className="wallet-dialog"
      aria-labelledby="wallet-title"
      onCancel={(event) => { event.preventDefault(); if (!dex.connecting) close(); }}
      onClick={(event) => { if (event.target === event.currentTarget && !dex.connecting) close(); }}
    >
      <div className="dialog-body">
        <div className="dialog-heading">
          <div>
            <p className="eyebrow">{dex.deployment?.chainName ?? "Network"}</p>
            <h2 id="wallet-title">{dex.wallet ? "Wallet" : "Connect wallet"}</h2>
          </div>
          <button className="close-button" type="button" aria-label="Close wallet dialog" disabled={dex.connecting} onClick={close}>
            <X size={20} />
          </button>
        </div>
        {dex.wallet ? (
          <>
            <p className="wallet-address">{dex.wallet.address}</p>
            <button className="secondary-button dialog-action" type="button" disabled={dex.busy} onClick={() => { dex.disconnect(); close(); }}>
              <Unplug size={16} aria-hidden="true" /> Disconnect
            </button>
          </>
        ) : (
          <>
            <p className="dialog-copy">Connect a browser wallet on {dex.deployment?.chainName ?? "the configured network"}.</p>
            <button
              className="wallet-choice"
              type="button"
              disabled={dex.connecting || !browserDetected || !dex.deployed}
              onClick={() => { void dex.connect().then((connected) => { if (connected) close(); }); }}
            >
              <WalletMinimal size={21} aria-hidden="true" />
              <span><strong>Browser wallet</strong><small>{browserDetected ? "MetaMask or another injected wallet." : "No extension detected."}</small></span>
              <ArrowRight size={17} aria-hidden="true" />
            </button>
            {!dex.deployed && <p className="dialog-copy">The contracts are not deployed yet, so wallet connection is disabled.</p>}
            {dex.connecting && <p className="dialog-copy" role="status">Connecting...</p>}
            {dex.notice?.tone === "error" && <p role="alert" className="quote-error">{dex.notice.message}</p>}
          </>
        )}
      </div>
    </dialog>
  );
}

function Receipt({ notice, dismiss, explorer }: { notice: Notice; dismiss: () => void; explorer?: string }) {
  const Icon = notice.tone === "pending" ? LoaderCircle : notice.tone === "success" ? Check : CircleAlert;
  return (
    <div className={`receipt receipt-${notice.tone}`} role={notice.tone === "error" ? "alert" : "status"}>
      <Icon size={19} className={notice.tone === "pending" ? "receipt-spinner" : ""} aria-hidden="true" />
      <div className="receipt-copy">
        <p>{notice.message}</p>
        {notice.hash && explorer && (
          <a href={explorer} target="_blank" rel="noreferrer">
            View transaction <MoveUpRight size={12} aria-hidden="true" />
          </a>
        )}
      </div>
      {notice.tone !== "pending" && <button className="close-button" type="button" aria-label="Dismiss status" onClick={dismiss}><X size={17} /></button>}
    </div>
  );
}

export function App() {
  const dex = useDex();
  const [walletOpen, setWalletOpen] = useState(false);
  const showWallet = () => setWalletOpen(true);
  const online = dex.market && !dex.chainError;
  const txLink = dex.deployment && dex.notice?.hash ? explorerTx(dex.deployment, dex.notice.hash) : undefined;

  return (
    <div className="app-shell">
      <header className="masthead">
        <div className="masthead-inner">
          <div className="brand-lockup">
            <img src="/basin.svg" alt="" width="34" height="34" />
            <span className="brand">basin</span>
          </div>
          <div className="header-actions">
            <span className={`chain-pill ${online ? "chain-online" : ""}`}>
              <span className="mini-dot" aria-hidden="true" /> {dex.deployment?.chainName ?? "Monad Testnet"}
            </span>
            <button
              className={`wallet-button ${dex.wallet ? "wallet-connected" : ""}`}
              type="button"
              onClick={showWallet}
              disabled={!dex.session || dex.busy}
              aria-label={dex.wallet ? "Manage wallet" : undefined}
            >
              <WalletMinimal size={16} aria-hidden="true" />
              {dex.wallet ? shortAddress(dex.wallet.address) : "Connect"}
            </button>
          </div>
        </div>
      </header>

      <main className="app-main">
        {dex.chainError && (
          <div className="connection-banner" role="alert">
            <CircleAlert size={18} aria-hidden="true" />
            <p>{dex.chainError}</p>
            <button className="secondary-button" type="button" onClick={dex.retry}>Retry</button>
          </div>
        )}
        <nav className="market-switcher" aria-label="Select market">
          {dex.markets.map((market) => (
            <button
              key={market.id}
              type="button"
              aria-pressed={dex.marketId === market.id || (!dex.marketId && dex.markets[0]?.id === market.id)}
              onClick={() => dex.selectMarket(market.id)}
            >
              {market.label}
            </button>
          ))}
        </nav>
        <TradePanel dex={dex} connect={showWallet} />
        <WalletTools dex={dex} />
        <MarketStats dex={dex} />
      </main>

      <footer className="page-footer">
        <span>Demo assets only. No real value.</span>
        <span>One router · two pools</span>
      </footer>
      {walletOpen && <WalletDialog dex={dex} close={() => setWalletOpen(false)} />}
      {dex.notice && !walletOpen && <Receipt notice={dex.notice} explorer={txLink} dismiss={() => dex.setNotice(null)} />}
    </div>
  );
}
