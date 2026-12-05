import Link from "next/link";
import { Card } from "@/components/Card";
import { PUBLIC_RPC } from "@prisma-eco/contracts";
import { createSupabasePublicClient } from "@/lib/supabase/public";

export const revalidate = 300;

type Live = { available: boolean; price?: number; change_pct?: number; high?: number; low?: number; pool?: number; history?: [number, number][] };

async function getLive(): Promise<Live | null> {
  try {
    const { data, error } = await createSupabasePublicClient().rpc(PUBLIC_RPC.economy);
    return error || !data ? null : (data as Live);
  } catch { return null; }
}

function Spark({ history }: { history: [number, number][] }) {
  if (history.length < 2) return null;
  const ys = history.map((h) => h[1]);
  const lo = Math.min(...ys), hi = Math.max(...ys), span = hi - lo || 1;
  const pts = history.map((h, i) => (i / (history.length - 1)) * 300 + "," + (56 - ((h[1] - lo) / span) * 52 - 2)).join(" ");
  return <svg viewBox="0 0 300 56" className="mt-3 h-14 w-full" role="img" aria-label="График курса за 24 часа"><polyline points={pts} fill="none" stroke="currentColor" strokeWidth="2" /></svg>;
}

export const metadata = { title: "Экономика", description: "PRISMA Points: награды, магазин, банк и биржа." };

const SECTIONS: [string, string][] = [
  ["PRISMA Points (PP)", "Внутренняя валюта сообщества. Баланс общий для игры, Telegram-бота и сайта. PP доступны участникам с одобренной анкетой."],
  ["Ежедневная и недельная награда", "Заходите в игру каждый день: награда растёт вместе с серией — от 3 до 8 PP, а на каждый третий день серии добавляется еда. За 4 отмеченных дня в неделю можно забрать недельную награду — 25 PP и бутылочки опыта."],
  ["Магазин", "В игре покупки сгруппированы по разделам. Часть потраченных PP попадает в фонд банка, поэтому игра не печатает валюту из воздуха."],
  ["Банк", "Срочные вклады на 7 или 30 дней. Минимум 10 PP за вклад, не больше 5000 PP во вкладах одновременно. Комиссия за открытие — 1%, досрочное закрытие стоит 5%. Проценты платятся из общего фонда и никогда не превышают его: пустой фонд платит меньше, но не создаёт PP."],
  ["Биржа", "Курс единицы PRISMA меняется по сделкам игроков, график виден в игре (/market) и на сайте. Комиссия 2% уходит в фонд банка. Лимиты: до 100 единиц за сделку, 30 сделок в день, позиция не больше 500 единиц."],
  ["Заказы и награды за голову", "Заказ: игрок резервирует PP и просит N предметов, другой игрок их приносит и получает цену минус 5% (комиссия идёт в фонд банка). Награда за голову — только по желанию: сначала игрок сам включает участие, и лишь после этого на него можно назначить награду. С выплаченной награды 10% идёт в фонд."],
  ["Сюжет и сезоны", "Главы, контракты и сезонные цели дают PP и отметки в профиле. Прогресс виден в кабинете и командой /story."],
];

export default async function EconomyPage() {
  const live = await getLive();
  return (
    <div className="mx-auto max-w-4xl px-4 py-10 sm:px-6">
      <h1 className="text-3xl font-semibold">Экономика PRISMA</h1>
      <p className="mt-2 text-[var(--muted-foreground)]">Как устроены PP: откуда берутся, на что тратятся и почему их нельзя «накрутить».</p>
      {live?.available ? (
        <Card className="mt-8 p-5">
          <h2 className="font-semibold">Сейчас на бирже</h2>
          <p className="mt-2 text-2xl font-semibold">{live.price} PP <span className="text-sm font-normal text-[var(--muted-foreground)]">({(live.change_pct ?? 0) > 0 ? "+" : ""}{live.change_pct ?? 0}% за 24 ч)</span></p>
          <p className="mt-1 text-sm text-[var(--muted-foreground)]">Макс. {live.high} · мин. {live.low} · фонд банка: {live.pool} PP</p>
          <Spark history={live.history || []} />
        </Card>
      ) : null}
      <div className="mt-8 space-y-4">
        {SECTIONS.map(([title, body]) => (
          <Card key={title} className="p-5">
            <h2 className="font-semibold">{title}</h2>
            <p className="mt-2 text-sm leading-6 text-[var(--muted-foreground)]">{body}</p>
          </Card>
        ))}
      </div>
      <p className="mt-6 text-sm text-[var(--muted-foreground)]">
        Свой баланс, вклады и курс смотрите в <Link className="underline" href="/app">кабинете</Link>. Остались вопросы — загляните в <Link className="underline" href="/faq">FAQ</Link>.
      </p>
    </div>
  );
}
