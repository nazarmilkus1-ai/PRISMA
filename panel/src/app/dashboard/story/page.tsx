import { createSupabaseServerClient } from "@/lib/supabase/server";
import { StoryQuestsPanel } from "@/components/StoryQuestsPanel";
import { requireAdmin } from "@/lib/require-admin";
import { STAFF_RPC } from "@prisma-eco/contracts";

export default async function StoryPage() {
  const admin = await requireAdmin("event.manage");
  if (!admin) return null;
  const supabase = await createSupabaseServerClient();
  const { data, error } = await supabase.rpc(STAFF_RPC.storyQuests);
  const quests = Array.isArray(data) ? data : [];
  return (
    <div className="space-y-6">
      <div>
        <h1 className="font-display text-2xl text-moon">Сюжет и сезонные события</h1>
        <p className="mt-1 text-sm text-moon-dim">Недельные контракты и сезонные задания. Главы сюжета открывают Нижний мир и Энд, поэтому их меняют только миграциями.</p>
      </div>
      {error && <div className="rounded-xl border border-danger/30 bg-danger/10 p-4 text-sm text-danger">Не удалось загрузить задания: {error.message}</div>}
      <StoryQuestsPanel initial={quests} />
    </div>
  );
}
