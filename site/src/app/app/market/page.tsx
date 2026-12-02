import { requireModuleUser } from "@/lib/access";
import { PageHeader } from "@prisma-eco/ui";
import { MarketPanel } from "@/components/MarketPanel";

export const metadata = { title: "Биржа PP" };

export default async function MarketPage() {
  await requireModuleUser("points");
  return (
    <div className="space-y-5">
      <PageHeader eyebrow="PRISMA POINTS" title="Биржа" description="Индекс PRISMA торгуется за PP. Цена меняется каждые 5 минут. Контрагент — фонд банка, поэтому PP не создаются из воздуха: выигрыш игрока — это убыток фонда и наоборот." />
      <MarketPanel />
    </div>
  );
}
