import { requireModuleUser } from "@/lib/access";
import { PageHeader } from "@prisma-eco/ui";
import { BankPanel } from "@/components/BankPanel";

export const metadata = { title: "Банк PP" };

export default async function BankPage() {
  await requireModuleUser("points");
  return (
    <div className="space-y-5">
      <PageHeader eyebrow="PRISMA POINTS" title="Банк" description="Вклады в PP под процент. Проценты платятся из общего фонда банка, поэтому PP не создаются из воздуха." />
      <BankPanel />
    </div>
  );
}
