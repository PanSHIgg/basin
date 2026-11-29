import { useEffect, useMemo, useRef, useState } from "react";
import { assertWallet, connectWallet, errorText, injectedWallet, makeMarket, openSession, preview, readMarket } from "./chain";
import type { Balances, Market, Order, Pool, Quote, Session, Stage, Wallet } from "./chain";

export type Notice = { tone: "pending" | "success" | "error" | "info"; message: string; hash?: string };

export function useDex() {
  const [session, setSession] = useState<Session | null>(null);
  const [marketId, setMarketId] = useState("");
  const [loadError, setLoadError] = useState("");
  const [readError, setReadError] = useState("");
  const [pool, setPool] = useState<Pool | null>(null);
  const [wallet, setWallet] = useState<Wallet | null>(null);
  const [account, setAccount] = useState<{ owner: string; marketId: string; balances: Balances } | null>(null);
  const [notice, setNotice] = useState<Notice | null>(null);
  const [connecting, setConnecting] = useState(false);
  const [revision, setRevision] = useState(0);
  const [attempt, setAttempt] = useState(0);
  const occupied = useRef(false);

  useEffect(() => {
    const controller = new AbortController();
    let loaded: Session | null = null;
    openSession(controller.signal).then((next) => {
      if (controller.signal.aborted) next.rpc.destroy();
      else {
        loaded = next;
        setSession(next);
        setMarketId((current) => current || next.deployment.markets[0]?.id || "");
      }
    }).catch((error) => {
      if (!controller.signal.aborted) setLoadError(errorText(error));
    });
    return () => {
      controller.abort();
      loaded?.rpc.destroy();
    };
  }, [attempt]);

  const market = useMemo<Market | null>(() => {
    if (!session || !marketId) return null;
    return makeMarket(session, marketId);
  }, [marketId, session]);

  const owner = wallet?.address;
  useEffect(() => {
    if (!market) return;
    let active = true;
    let reading = false;
    const sync = async () => {
      if (reading) return;
      reading = true;
      try {
        const snapshot = await readMarket(market, owner);
        if (!active) return;
        setPool(snapshot.pool);
        if (owner && snapshot.balances) setAccount({ owner, marketId: market.config.id, balances: snapshot.balances });
        setReadError("");
      } catch (error) {
        if (active) setReadError(errorText(error));
      } finally {
        reading = false;
      }
    };
    void sync();
    const timer = window.setInterval(sync, 8_000);
    return () => {
      active = false;
      window.clearInterval(timer);
    };
  }, [market, owner, revision]);

  useEffect(() => {
    if (!wallet) return;
    const provider = injectedWallet();
    const invalidate = () => {
      setWallet(null);
      setAccount(null);
      setNotice({ tone: "info", message: `Wallet changed. Reconnect on ${session?.deployment.chainName ?? "the selected network"} to continue.` });
    };
    provider?.on?.("chainChanged", invalidate);
    provider?.on?.("accountsChanged", invalidate);
    return () => {
      provider?.removeListener?.("chainChanged", invalidate);
      provider?.removeListener?.("accountsChanged", invalidate);
      wallet.signer.provider.destroy();
    };
  }, [session?.deployment.chainName, wallet]);

  async function connect() {
    if (!session || occupied.current) return false;
    occupied.current = true;
    setConnecting(true);
    try {
      const next = await connectWallet(session);
      await assertWallet(session, market, next);
      setWallet(next);
      setNotice(null);
      return true;
    } catch (error) {
      setNotice({ tone: "error", message: errorText(error) });
      return false;
    } finally {
      setConnecting(false);
      occupied.current = false;
    }
  }

  async function transact(
    success: string, action: (active: Market, signer: Wallet, stage: Stage) => Promise<string>,
  ) {
    if (!market || !wallet || readError || occupied.current) return;
    occupied.current = true;
    const stage: Stage = (message, hash) => setNotice({ tone: "pending", message, hash });
    stage("Checking wallet");
    try {
      await assertWallet(market.session, market, wallet);
      const hash = await action(market, wallet, stage);
      setNotice({ tone: "success", message: success, hash });
    } catch (error) {
      setNotice({ tone: "error", message: errorText(error) });
    } finally {
      setRevision((previous) => previous + 1);
      occupied.current = false;
    }
  }

  return {
    session,
    deployment: session?.deployment ?? null,
    markets: session?.deployment.markets ?? [],
    market,
    marketId,
    pool,
    wallet,
    notice,
    connecting,
    connect,
    transact,
    revision,
    deployed: Boolean(market),
    balances: owner && account?.owner === owner && account.marketId === market?.config.id ? account.balances : null,
    busy: notice?.tone === "pending",
    chainError: loadError || readError,
    retry: () => {
      setReadError("");
      if (!session) {
        setLoadError("");
        setAttempt((previous) => previous + 1);
      } else setRevision((previous) => previous + 1);
    },
    selectMarket: (id: string) => {
      if (occupied.current || id === marketId) return;
      setMarketId(id);
      setPool(null);
      setAccount(null);
      setNotice(null);
    },
    disconnect: () => {
      if (occupied.current) return;
      setWallet(null);
      setAccount(null);
      setNotice(null);
    },
    setNotice,
  };
}

export type DexState = ReturnType<typeof useDex>;

type PreviewState = { key: string; quote?: Quote; error?: string };

export function usePreview(market: Market | null, pool: Pool | null, order: Order | null, revision: number) {
  const [result, setResult] = useState<PreviewState | null>(null);
  const orderKey = order?.kind === "swap" ? `swap/${order.tokenIn}/${order.input}`
    : order?.kind === "add" ? `add/${order.caps[0]}/${order.caps[1]}`
    : order?.kind === "remove" ? `remove/${order.lp}` : "";
  const key = orderKey && pool && market
    ? `${market.config.id}/${orderKey}/${pool.reserves[0]}/${pool.reserves[1]}/${pool.supply}/${revision}`
    : "";
  useEffect(() => {
    if (!market || !order || !key) return;
    let active = true;
    const timer = window.setTimeout(() => {
      preview(market, order).then((quote) => {
        if (active) setResult({ key, quote });
      }).catch((error) => {
        if (active) setResult({ key, error: errorText(error) });
      });
    }, 180);
    return () => {
      active = false;
      window.clearTimeout(timer);
    };
  }, [key, market, order]);
  return {
    quote: result?.key === key ? result.quote : undefined,
    error: result?.key === key ? result.error : undefined,
    loading: Boolean(key && result?.key !== key),
  };
}
