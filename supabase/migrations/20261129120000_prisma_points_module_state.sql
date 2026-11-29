-- PRISMA Points (/pp in the bot) is gated by the "points" module (bot/main.py attaches the module gate),
-- but no state row for it was ever created, so the gate failed closed and /pp answered "feature unavailable".
-- Forward-only, idempotent. Committed to the repository only; apply to production with approval.
insert into public.prisma_module_states(module_id, enabled)
values ('points', true)
on conflict (module_id) do nothing;
