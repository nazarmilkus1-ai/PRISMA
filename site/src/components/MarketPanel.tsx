"use client";

import { useCallback, useEffect, useMemo, useState } from "react";
import { PARTICIPANT_RPC } from "@prisma-eco/contracts";
import { createSupabaseBrowserClient } from "@/lib/supabase/client";

type Status = {
  success: boolean; error?: string; price: number; change_pct: number; high: number; low: number; fee_pct: number;
  max_trade: number; balance: number; pool: number; units: number; spent: number; value: number; history: [number, number][];
};

const ERRORS: Record<string, string> = {
  NOT_A_MEMBER: "Биржа доступна участникам с одобренной заявкой.",
  INSUFFICIENT_PP: "Не хватает PP.",
  INVALID_UNITS: "За сделку можно от 1 до 100 единиц.",
  DAILY_LIMIT: "Лимит: 30 сделок в день.",
  POSITION_LIMIT: "Лимит позиции: 500 единиц.",
  MARKET_FULL: "Рынок переполнен (ограничен фондом банка). Попробуйте позже.",
  NOT_ENOUGH_UNITS: "У вас нет столько единиц.",
};

function Chart({ history }: { history: [number, number][] }) {
  const W = 720, H = 240, P = 28;
  const view = useMemo(() => {
    if (history.length < 2) return null;
    const prices = history.map(h => h[1]);
    const min = Math.min(...prices), max = Math.max(...prices);
    const span = Math.max(max - min, 0.01);
    const t0 = history[0][0], t1 = history[history.length - 1][0];
    const x = (t: number) => P + ((t - t0) / Math.max(t1 - t0, 1)) * (W - P * 2);
    const y = (v: number) => H - P - ((v - min) / span) * (H - P * 2);
    const line = history.map(([t, v]) => `${x(t).toFixed(1)},${y(v).toFixed(1)}`).join(" ");
    const area = `${x(t0)},${H - P} ${line} ${x(t1)},${H - P}`;
    const up = prices[prices.length - 1] >= prices[0];
    return { line, area, min, max, up, last: y(prices[prices.length - 1]) };
  }, [history]);
  if (!view) return <p className="text-sm text-[var(--muted-foreground)]">График появится после первых тиков.</p>;
  const color = view.up ? "#22c55e" : "#ef4444";
  return (
    <svg viewBox={`0 0 ${W} ${H}`} className="w-full" role="img" aria-label="График индекса PRISMA за 24 часа">
      <defs><linearGradient id="mk" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stopColor={color} stopOpacity=".35" /><stop offset="1" stopColor={color} stopOpacity="0" /></linearGradient></defs>
      <polygon points={view.area} fill="url(#mk)" />
      <polyline points={view.line} fill="none" stroke={color} strokeWidth="2" strokeLinejoin="round" />
      <line x1={P} x2={W - P} y1={view.last} y2={view.last} stroke={color} strokeDasharray="4 4" opacity=".5" />
      <text x={W - P} y={14} textAnchor="end" fontSize="11" fill="currentColor" opacity=".6">макс {view.max.toFixed(2)}</text>
      <text x={W - P} y={H - 6} textAnchor="end" fontSize="11" fill="currentColor" opacity=".6">мин {view.min.toFixed(2)}</text>
    </svg>
  );
}

export function MarketPanel() {
  const [status, setStatus] = useState<Status | null>(null);
  const [units, setUnits] = useState("10");
  const [message, setMessage] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    const db = createSupabaseBrowserClient();
    const { data, error } = await db.rpc(PARTICIPANT_RPC.marketStatus);
    if (error || !data) { setMessage("Не удалось загрузить биржу. Попробуйте позже."); return; }
    const result = data as Status;
    if (!result.success) { setMessage(ERRORS[result.error || ""] || "Биржа сейчас недоступна."); return; }
    setStatus(result);
  }, []);
  useEffect(() => {
    void load();
    const timer = setInterval(() => void load(), 60_000);
    return () => clearInterval(timer);
  }, [load]);

  async function trade(side: "buy" | "sell") {
    setBusy(true); setMessage(null);
    const db = createSupabaseBrowserClient();
    const { data, error } = await db.rpc(PARTICIPANT_RPC.marketTrade, { p_side: side, p_units: Number(units) });
    setBusy(false);
    if (error || !data) { setMessage("Ошибка связи, попробуйте позже."); return; }
    const r = data as any;
    if (!r.success) setMessage(ERRORS[r.error] || "Не получилось.");
    else if (side === "buy") setMessage(`Куплено ${r.units} ед. по ${r.price}: списано ${r.paid} PP.`);
    else setMessage(`Продано ${r.units} ед. по ${r.price}: получено ${r.received} PP (${r.pnl >= 0 ? "+" : ""}${r.pnl} PP к вложенному).`);
    await load();
  }

  if (!status) return <p className="text-sm text-[var(--muted-foreground)]">{message || "Загрузка…"}</p>;
  const up = status.change_pct >= 0;
  return (
    <div className="space-y-5">
      <div className="prisma-glass-surface rounded-xl border p-4">
        <div className="flex flex-wrap items-baseline gap-3">
          <p className="text-3xl font-semibold">{status.price.toFixed(2)} <span className="text-base font-normal text-[var(--muted-foreground)]">PP</span></p>
          <p className={`text-sm font-medium ${up ? "text-green-500" : "text-red-500"}`}>{up ? "+" : ""}{status.change_pct}% за 24 ч</p>
          <p className="text-xs text-[var(--muted-foreground)]">макс {status.high} · мин {status.low}</p>
        </div>
        <div className="mt-3"><Chart history={status.history} /></div>
      </div>

      <div className="grid gap-3 sm:grid-cols-3">
        <div className="prisma-glass-surface rounded-xl border p-4"><p className="text-xs text-[var(--muted-foreground)]">Баланс</p><p className="mt-1 text-xl font-semibold">{status.balance} PP</p></div>
        <div className="prisma-glass-surface rounded-xl border p-4"><p className="text-xs text-[var(--muted-foreground)]">Ваша позиция</p><p className="mt-1 text-xl font-semibold">{status.units} ед. <span className="text-sm font-normal text-[var(--muted-foreground)]">≈ {status.value} PP</span></p></div>
        <div className="prisma-glass-surface rounded-xl border p-4"><p className="text-xs text-[var(--muted-foreground)]">Вложено</p><p className="mt-1 text-xl font-semibold">{status.spent} PP</p></div>
      </div>

      <div className="prisma-glass-surface rounded-xl border p-4">
        <div className="flex flex-wrap items-end gap-3">
          <label className="text-xs">Единиц (1–{status.max_trade})
            <input value={units} onChange={e => setUnits(e.target.value.replace(/\D/g, ""))} inputMode="numeric" className="prisma-glass-control mt-1 block h-9 w-28 rounded-lg border px-3 text-sm" />
          </label>
          <button type="button" disabled={busy || !units} onClick={() => trade("buy")} className="h-9 rounded-lg border border-green-500/50 px-4 text-sm font-medium text-green-500 disabled:opacity-50">Купить</button>
          <button type="button" disabled={busy || !units} onClick={() => trade("sell")} className="h-9 rounded-lg border border-red-500/50 px-4 text-sm font-medium text-red-500 disabled:opacity-50">Продать</button>
        </div>
        <p className="mt-3 text-xs text-[var(--muted-foreground)]">Комиссия {status.fee_pct}% с каждой сделки идёт в фонд банка. Фонд сейчас: {status.pool} PP. Выплаты не больше суммы фонда. Это игровая механика, а не финансовый инструмент: цена — случайное блуждание вокруг 10 PP.</p>
      </div>
      {message ? <p className="rounded-lg border px-3 py-2 text-sm">{message}</p> : null}
    </div>
  );
}
