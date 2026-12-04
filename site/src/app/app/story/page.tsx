import { requireModuleUser } from "@/lib/access";
import { PageHeader } from "@prisma-eco/ui";
import { StoryPanel } from "@/components/StoryPanel";

export const metadata = { title: "Сюжет" };

export default async function StoryPage() {
  await requireModuleUser("points");
  return (
    <div className="space-y-5">
      <PageHeader eyebrow="PRISMA STORY" title="Сюжет" description="Главы открывают Нижний мир и Энд. Задания выполняются в игре, здесь виден твой прогресс." />
      <StoryPanel />
    </div>
  );
}
