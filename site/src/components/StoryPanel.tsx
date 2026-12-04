"use client";

import { useEffect, useState } from "react";
import { PARTICIPANT_RPC } from "@prisma-eco/contracts";
import { createSupabaseBrowserClient } from "@/lib/supabase/client";

type Quest = {
  id: string; scope: "story" | "contract" | "season"; title: string; description: string; amount: number;
  reward_pp: number; reward_item: string | null; reward_item_amount: number | null; progress: number; completed: boolean; claimed: boolean;
};
type Story = { success: boolean; error?: string; chapter: number; nether: boolean; end: boolean; finished: boolean; quests: Quest[] };

const CHAPTERS = 7;
const SCOPES: { id: Quest["scope"]; title: string }[] = [
  { id: "story", title: "Текущая глава" },
  { id: "contract", title: "Контракты недели" },
  { id: "season", title: "Сезонные события" },
];

function reward(q: Quest) {
  const parts = [];
  if (q.reward_pp) parts.push(`${q.reward_pp} PP`);
  if (q.reward_item) parts.push(`${q.reward_item_amount ?? 1} × ${q.reward_item}`);
  return parts.join(" + ") || "без награды";
}

export function StoryPanel() {
  const [story, setStory] = useState<Story | null>(null);
  const [message, setMessage] = useState<string | null>(null);

  useEffect(() => {
    void (async () => {
      const db = createSupabaseBrowserClient();
      const { data, error } = await db.rpc(PARTICIPANT_RPC.storyStatus);
      const result = data as Story | null;
      if (error || !result) return setMessage("Не удалось загрузить сюжет. Попробуй позже.");
      if (!result.success) return setMessage("Сюжет доступен участникам с одобренной заявкой.");
      setStory(result);
    })();
  }, []);

  if (!story) return <p className="text-sm text-[var(--muted-foreground)]">{message || "Загрузка…"}</p>;
  const done = story.finished ? CHAPTERS : story.chapter - 1;
  return (
    <div className="space-y-5">
      <div className="prisma-glass-surface rounded-xl border p-4">
        <p className="text-sm text-[var(--muted-foreground)]">{story.finished ? "Сюжет пройден" : `Глава ${story.chapter} из ${CHAPTERS}`}</p>
        <div className="mt-3 flex gap-1.5" role="img" aria-label={`Пройдено глав: ${done} из ${CHAPTERS}`}>
          {Array.from({ length: CHAPTERS }, (_, i) => (
            <span key={i} className={`h-2 flex-1 rounded-full ${i < done ? "bg-green-500" : i === done && !story.finished ? "bg-yellow-500" : "bg-[var(--border)]"}`} />
          ))}
        </div>
        <p className="mt-3 text-sm">
          Нижний мир: <b>{story.nether ? "открыт" : "закрыт, нужна 4 глава"}</b>. Энд: <b>{story.end ? "открыт" : "закрыт, нужна 6 глава"}</b>.
        </p>
      </div>
      {SCOPES.map(({ id, title }) => {
        const items = story.quests.filter((q) => q.scope === id);
        if (!items.length) return null;
        return (
          <section key={id} className="space-y-2">
            <h2 className="text-sm font-semibold">{title}</h2>
            {items.map((q) => {
              const pct = Math.min(100, Math.round((q.progress / Math.max(q.amount, 1)) * 100));
              return (
                <div key={q.id} className="prisma-glass-surface rounded-xl border p-4">
                  <div className="flex flex-wrap items-baseline justify-between gap-2">
                    <p className="font-medium">{q.title}</p>
                    <p className="text-xs text-[var(--muted-foreground)]">Награда: {reward(q)}</p>
                  </div>
                  <p className="mt-1 text-sm text-[var(--muted-foreground)]">{q.description}</p>
                  <div className="mt-3 h-2 overflow-hidden rounded-full bg-[var(--border)]"><div className={`h-full ${q.completed ? "bg-green-500" : "bg-blue-500"}`} style={{ width: `${pct}%` }} /></div>
                  <p className="mt-1 text-xs">{q.claimed ? "Награда получена" : q.completed ? "Выполнено, забери награду в игре: /story" : `${q.progress} из ${q.amount}`}</p>
                </div>
              );
            })}
          </section>
        );
      })}
    </div>
  );
}
