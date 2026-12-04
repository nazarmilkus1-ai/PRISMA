-- Covering indexes for foreign keys flagged by the performance advisor. Data is not touched.
create index if not exists events_prize_user_idx on public.events(prize_user_id);
create index if not exists guardian_proposals_decided_by_idx on public.guardian_proposals(decided_by);
create index if not exists minecraft_chat_bridge_queue_actor_idx on public.minecraft_chat_bridge_queue(actor_user_id);
create index if not exists pp_bounties_claimed_by_idx on public.pp_bounties(claimed_by);
create index if not exists pp_bounties_placer_idx on public.pp_bounties(placer_id);
create index if not exists pp_ledger_actor_idx on public.pp_ledger(actor_user_id);
create index if not exists pp_orders_filled_by_idx on public.pp_orders(filled_by);
create index if not exists pp_purchases_sku_idx on public.pp_purchases(sku);
create index if not exists prisma_module_states_updated_by_idx on public.prisma_module_states(updated_by);
create index if not exists story_progress_quest_idx on public.story_progress(quest_id);
create index if not exists support_requests_user_idx on public.support_requests(user_id);
