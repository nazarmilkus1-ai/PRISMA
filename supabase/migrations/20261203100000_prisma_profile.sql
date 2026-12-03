-- Player profile card: one read-only RPC that aggregates PP, clan, story, daily streak, bank and exchange for the in-game GUI.
create or replace function public.mc_profile(p_user_id uuid) returns json
language plpgsql security definer set search_path='' as $function$
declare nick text; joined timestamptz;
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  select u.minecraft_nickname, u.created_at into nick, joined from public.users u where u.id = p_user_id;
  return json_build_object('success', true,
    'nick', nick,
    'joined', joined,
    'balance', coalesce((select balance from public.pp_accounts where user_id = p_user_id), 0),
    'clan_name', (select c.name from public.clan_members cm join public.clans c on c.id = cm.clan_id where cm.user_id = p_user_id limit 1),
    'clan_tag', (select c.tag from public.clan_members cm join public.clans c on c.id = cm.clan_id where cm.user_id = p_user_id limit 1),
    'clan_role', (select cm.role from public.clan_members cm where cm.user_id = p_user_id limit 1),
    'chapter', coalesce((select chapter from public.story_state where user_id = p_user_id), 1),
    'quests_done', coalesce((select count(*) from public.story_progress where user_id = p_user_id and completed and claimed), 0),
    'streak', coalesce((select case when last_day >= private.pp_today() - 1 then streak else 0 end from public.pp_daily_state where user_id = p_user_id), 0),
    'bank_open', coalesce((select sum(principal) from public.pp_bank_deposits where user_id = p_user_id and status = 'open'), 0),
    'market_units', coalesce((select units from public.market_positions where user_id = p_user_id), 0),
    'orders_active', coalesce((select count(*) from public.pp_orders where poster_id = p_user_id and status in ('open','filled')), 0),
    'bounty_optin', coalesce((select enabled from public.pp_bounty_optin where user_id = p_user_id), false)
  );
end;
$function$;
revoke all on function public.mc_profile(uuid) from public, anon, authenticated;
grant execute on function public.mc_profile(uuid) to service_role;
