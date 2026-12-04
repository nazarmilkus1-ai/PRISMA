"use client";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { Card } from "@/components/ui";

type Quest = {
  id: string; scope: "contract" | "season"; title: string; description: string; kind: string; target: string;
  amount: number; reward_pp: number; starts_at: string | null; ends_at: string | null; active: boolean;
};

async function send(body: Record<string, unknown>): Promise<string | null> {
  const res = await fetch("/admin/api/story-quests", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
  if (res.ok) return null;
  const data = await res.json().catch(() => ({}));
  return typeof data.error === "string" ? data.error : "Не удалось сохранить.";
}

export function StoryQuestsPanel({ initial }: { initial: Quest[] }) {
  const router = useRouter();
  const [error, setError] = useState<string | null>(null);
  const [form, setForm] = useState({ id: "", scope: "season", title: "", description: "", kind: "kill", target: "", amount: "10", rewardPp: "5", startsAt: "", endsAt: "" });
  const set = (key: string, value: string) => setForm((f) => ({ ...f, [key]: value }));

  async function toggle(q: Quest) {
    setError(await send({ action: "UPDATE", id: q.id, active: !q.active }));
    router.refresh();
  }
  async function create() {
    const err = await send({
      action: "CREATE", id: form.id, scope: form.scope, title: form.title, description: form.description, kind: form.kind, target: form.target,
      amount: Number(form.amount), rewardPp: Number(form.rewardPp),
      startsAt: form.startsAt ? new Date(form.startsAt).toISOString() : undefined, endsAt: form.endsAt ? new Date(form.endsAt).toISOString() : undefined,
    });
    setError(err);
    if (!err) { setForm((f) => ({ ...f, id: "", title: "", description: "", target: "" })); router.refresh(); }
  }

  const input = "h-9 w-full rounded-lg border border-white/10 bg-transparent px-3 text-sm";
  return (
    <div className="space-y-6">
      {error && <div className="rounded-xl border border-danger/30 bg-danger/10 p-3 text-sm text-danger">{error}</div>}
      <Card className="p-4">
        <h2 className="text-sm font-semibold">Новое задание</h2>
        <div className="mt-3 grid gap-3 sm:grid-cols-3">
          <label className="text-xs">ID (a-z, 0-9, _)<input className={input} value={form.id} onChange={(e) => set("id", e.target.value)} /></label>
          <label className="text-xs">Тип
            <select className={input} value={form.scope} onChange={(e) => set("scope", e.target.value)}><option value="season">Сезонное</option><option value="contract">Недельный контракт</option></select>
          </label>
          <label className="text-xs">Название<input className={input} value={form.title} onChange={(e) => set("title", e.target.value)} /></label>
          <label className="text-xs sm:col-span-3">Описание<input className={input} value={form.description} onChange={(e) => set("description", e.target.value)} /></label>
          <label className="text-xs">Действие
            <select className={input} value={form.kind} onChange={(e) => set("kind", e.target.value)}><option value="kill">Убить</option><option value="mine">Добыть</option><option value="visit">Посетить</option><option value="deliver">Сдать</option></select>
          </label>
          <label className="text-xs">Цель (ZOMBIE, DIAMOND_ORE, %_LOG)<input className={input} value={form.target} onChange={(e) => set("target", e.target.value)} /></label>
          <label className="text-xs">Количество<input className={input} inputMode="numeric" value={form.amount} onChange={(e) => set("amount", e.target.value.replace(/\D/g, ""))} /></label>
          <label className="text-xs">Награда PP (до 100)<input className={input} inputMode="numeric" value={form.rewardPp} onChange={(e) => set("rewardPp", e.target.value.replace(/\D/g, ""))} /></label>
          <label className="text-xs">Начало (для сезонных)<input type="datetime-local" className={input} value={form.startsAt} onChange={(e) => set("startsAt", e.target.value)} /></label>
          <label className="text-xs">Конец (для сезонных)<input type="datetime-local" className={input} value={form.endsAt} onChange={(e) => set("endsAt", e.target.value)} /></label>
        </div>
        <button type="button" onClick={create} className="mt-4 h-9 rounded-lg border border-white/20 px-4 text-sm font-medium">Создать</button>
      </Card>

      <div className="space-y-2">
        {initial.length === 0 && <p className="text-sm text-moon-dim">Заданий пока нет.</p>}
        {initial.map((q) => (
          <Card key={q.id} className="flex flex-wrap items-center justify-between gap-3 p-4">
            <div className="min-w-0">
              <p className="font-medium">{q.title} <span className="text-xs text-moon-dim">({q.scope === "season" ? "сезонное" : "контракт"}, {q.id})</span></p>
              <p className="text-sm text-moon-dim">{q.description}</p>
              <p className="mt-1 text-xs text-moon-dim">{q.kind}:{q.target} × {q.amount}, награда {q.reward_pp} PP{q.ends_at ? `, до ${new Date(q.ends_at).toLocaleDateString("ru-RU")}` : ""}</p>
            </div>
            <button type="button" onClick={() => toggle(q)} className="h-8 rounded-lg border border-white/20 px-3 text-xs">{q.active ? "Выключить" : "Включить"}</button>
          </Card>
        ))}
      </div>
    </div>
  );
}
