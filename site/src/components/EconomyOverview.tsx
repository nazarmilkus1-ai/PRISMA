"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { PARTICIPANT_RPC } from "@prisma-eco/contracts";
import { createSupabaseBrowserClient } from "@/lib/supabase/client";

type Bank = { success: boolean; open_total?: number; deposits?: { matured: boolean }[] };
type Market = { success: boolean; price?: number; change_pct?: number; units?: number; value?: number };

export function EconomyOverview() {
  const [bank, setBank] = useState<Bank | null>(null);
  const [market, setMarket] = useState<Market | null>(null);

  useEffect(() => {
    const db = createSupabaseBrowserClient();
    void db.rpc(PARTICIPANT_RPC.bankStatus).then(({ data }) => setBank((data as Bank) || null));
    void db.rpc(PARTICIPANT_RPC.marketStatus).then(({ data }) => setMarket((data as Market) || null));
  }, []);

  const ready = (bank?.deposits || []).filter((d) => d.matured).length;
  const change = market?.change_pct ?? 0;
  const items = [
    bank?.success && {
      href: "/app/bank", title: "Банк",
      text: (bank.open_total ?? 0) + " PP во вкладах" + (ready ? ", готово к выдаче: " + ready : ""),
    },
    market?.success && {
      href: "/app/market", title: "Биржа",
      text: "курс " + market.price + " PP (" + (change > 0 ? "+" : "") + change + "%)" +
        (market.units ? ", у вас " + market.units + " ед. ≈ " + market.value + " PP" : ""),
    },
    { href: "/app/story", title: "Сюжет", text: "главы, контракты и сезон" },
  ].filter(Boolean) as { href: string; title: string; text: string }[];

  return (
    <div className="grid gap-3 sm:grid-cols-3">
      {items.map((i) => (
        <Link key={i.href} href={i.href} className="rounded-lg border border-[var(--border)] p-3 transition hover:bg-[var(--muted)]">
          <div className="text-sm font-medium">{i.title}</div>
          <div className="text-xs text-[var(--muted-foreground)]">{i.text}</div>
        </Link>
      ))}
    </div>
  );
}
