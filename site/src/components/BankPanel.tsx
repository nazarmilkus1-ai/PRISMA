"use client";

import { useCallback, useEffect, useState } from "react";
import { PARTICIPANT_RPC } from "@prisma-eco/contracts";
import { createSupabaseBrowserClient } from "@/lib/supabase/client";

type Deposit = { id: string; principal: number; days: number; rate: number; interest: number; matures_at: string; matured: boolean };
type Status = {
  success: boolean; error?: string; balance: number; pool: number; min_deposit: number; max_total: number;
  fee_pct: number; penalty_pct: number; open_total: number; plans: { days: number; rate: number }[]; deposits: Deposit[];
};

const ERRORS: Record<string, string> = {
  NOT_A_MEMBER: "Банк доступен участникам с одобренной заявкой.",
  INSUFFICIENT_PP: "Не хватает PP.",
  AMOUNT_TOO_SMALL: "Минимальный вклад — 10 PP.",
  LIMIT_REACHED: "Лимит: не больше 5000 PP во вкладах одновременно.",
  INVALID_TERM: "Неверный срок вклада.",
  NOT_FOUND: "Вклад не найден (возможно, уже закрыт).",
};

export function BankPanel() {
  const [status, setStatus] = useState<Status | null>(null);
  const [amount, setAmount] = useState("100");
  const [days, setDays] = useState(7);
  const [message, setMessage] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    const db = createSupabaseBrowserClient();
    const { data, error } = await db.rpc(PARTICIPANT_RPC.bankStatus);
    if (error || !data) { setMessage("Не удалось загрузить банк. Попробуйте позже."); return; }
    const result = data as Status;
    if (!result.success) { setMessage(ERRORS[result.error || ""] || "Банк сейчас недоступен."); return; }
    setStatus(result);
  }, []);
  useEffect(() => { void load(); }, [load]);

  async function run(rpc: string, args: Record<string, unknown>, done: (r: any) => string) {
    setBusy(true); setMessage(null);
    const db = createSupabaseBrowserClient();
    const { data, error } = await db.rpc(rpc, args);
    setBusy(false);
    if (error || !data) { setMessage("Ошибка связи, попробуйте позже."); return; }
    const result = data as any;
    setMessage(result.success ? done(result) : ERRORS[result.error] || "Не получилось.");
    await load();
  }

  if (!status) return <p className="text-sm text-[var(--muted-foreground)]">{message || "Загрузка…"}</p>;
  const fmt = (v: string) => new Date(v).toLocaleDateString("ru-RU");

  return (
    <div className="space-y-5">
      <div className="grid gap-3 sm:grid-cols-3">
        <div className="prisma-glass-surface rounded-xl border p-4"><p className="text-xs text-[var(--muted-foreground)]">Ваш баланс</p><p className="mt-1 text-xl font-semibold">{status.balance} PP</p></div>
        <div className="prisma-glass-surface rounded-xl border p-4"><p className="text-xs text-[var(--muted-foreground)]">Фонд банка</p><p className="mt-1 text-xl font-semibold">{status.pool} PP</p></div>
        <div className="prisma-glass-surface rounded-xl border p-4"><p className="text-xs text-[var(--muted-foreground)]">Во вкладах</p><p className="mt-1 text-xl font-semibold">{status.open_total} / {status.max_total} PP</p></div>
      </div>

      <div className="prisma-glass-surface rounded-xl border p-4">
        <p className="text-sm font-semibold">Новый вклад</p>
        <div className="mt-3 flex flex-wrap items-end gap-3">
          <label className="text-xs">Срок
            <select value={days} onChange={e => setDays(Number(e.target.value))} className="prisma-glass-control mt-1 block h-9 rounded-lg border px-3 text-sm">
              {status.plans.map(p => <option key={p.days} value={p.days}>{p.days} дней · {p.rate}%</option>)}
            </select>
          </label>
          <label className="text-xs">Сумма, PP
            <input value={amount} onChange={e => setAmount(e.target.value.replace(/\D/g, ""))} inputMode="numeric" className="prisma-glass-control mt-1 block h-9 w-32 rounded-lg border px-3 text-sm" />
          </label>
          <button type="button" disabled={busy || !amount} onClick={() => run(PARTICIPANT_RPC.bankOpen, { p_amount: Number(amount), p_days: days }, r => `Вклад открыт: ${r.principal} PP (комиссия ${r.fee} PP).`)} className="h-9 rounded-lg border px-4 text-sm font-medium disabled:opacity-50">Открыть вклад</button>
        </div>
        <p className="mt-3 text-xs text-[var(--muted-foreground)]">Минимум {status.min_deposit} PP, комиссия {status.fee_pct}% при открытии. Досрочное снятие — штраф {status.penalty_pct}% и без процентов. Проценты ограничены половиной фонда, пустой фонд платит меньше, но не больше.</p>
      </div>

      {message ? <p className="rounded-lg border px-3 py-2 text-sm">{message}</p> : null}

      <div className="space-y-2">
        <p className="text-xs font-semibold uppercase tracking-widest text-[var(--muted-foreground)]">Ваши вклады</p>
        {status.deposits.length === 0 ? <p className="text-sm text-[var(--muted-foreground)]">Открытых вкладов нет.</p> : null}
        {status.deposits.map(d => (
          <div key={d.id} className="prisma-glass-surface flex flex-wrap items-center justify-between gap-3 rounded-xl border p-4">
            <div>
              <p className="text-sm font-semibold">{d.principal} PP · {d.days} дн. · {d.rate}%</p>
              <p className="text-xs text-[var(--muted-foreground)]">Проценты: +{d.interest} PP · {d.matured ? "срок вышел" : `до ${fmt(d.matures_at)}`}</p>
            </div>
            <button type="button" disabled={busy} onClick={() => run(PARTICIPANT_RPC.bankClose, { p_deposit_id: d.id }, r => r.early ? `Досрочно снято: +${r.payout} PP (штраф ${r.penalty} PP).` : `Вклад закрыт: +${r.payout} PP, проценты ${r.interest} PP.`)} className="rounded-lg border px-3 py-1.5 text-xs disabled:opacity-50">{d.matured ? "Забрать с процентами" : "Снять досрочно"}</button>
          </div>
        ))}
      </div>
    </div>
  );
}
