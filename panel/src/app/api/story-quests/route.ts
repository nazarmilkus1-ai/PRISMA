import { NextResponse } from "next/server";
import { safeApiError } from "@/lib/api-error";
import { z } from "zod";
import { requireAdminContext } from "@/lib/require-admin";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { STAFF_RPC } from "@prisma-eco/contracts";

const Schema = z.object({
  action: z.enum(["CREATE", "UPDATE"]),
  id: z.string().trim().regex(/^[a-z0-9_]{3,48}$/),
  scope: z.enum(["contract", "season"]).optional(),
  title: z.string().trim().min(2).max(80).optional(),
  description: z.string().trim().min(2).max(300).optional(),
  kind: z.enum(["kill", "mine", "deliver", "visit"]).optional(),
  target: z.string().trim().regex(/^[A-Za-z0-9_%]{1,64}$/).optional(),
  amount: z.number().int().min(1).max(5000).optional(),
  rewardPp: z.number().int().min(0).max(100).optional(),
  startsAt: z.string().datetime().optional(),
  endsAt: z.string().datetime().optional(),
  active: z.boolean().optional(),
});

export async function POST(request: Request) {
  const context = await requireAdminContext("event.manage");
  if (!context) return NextResponse.json({ error: "forbidden" }, { status: 403 });
  const parsed = Schema.safeParse(await request.json().catch(() => ({})));
  if (!parsed.success) return NextResponse.json({ error: parsed.error.flatten() }, { status: 400 });
  const d = parsed.data;
  const supabase = await createSupabaseServerClient();
  const { data, error } = await supabase.rpc(STAFF_RPC.manageStoryQuest, {
    p_action: d.action, p_id: d.id, p_scope: d.scope ?? null, p_title: d.title ?? null, p_description: d.description ?? null,
    p_kind: d.kind ?? null, p_target: d.target ?? null, p_amount: d.amount ?? null, p_reward_pp: d.rewardPp ?? null,
    p_starts_at: d.startsAt ?? null, p_ends_at: d.endsAt ?? null, p_active: d.active ?? null,
  });
  if (error) return NextResponse.json({ error: safeApiError(error, "Не удалось сохранить задание.") }, { status: 409 });
  return NextResponse.json({ ok: true, result: data }, { status: 200 });
}
