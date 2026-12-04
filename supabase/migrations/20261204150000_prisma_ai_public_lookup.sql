-- Read-only facts the chat AI may state in a group: no Telegram ids, no application details, nothing about non-members.
create or replace function public.bot_public_player_lookup(p_query text) returns json
language plpgsql security definer set search_path='' as $function$
declare q text := lower(ltrim(trim(coalesce(p_query, '')), '@.')); u record;
begin
  if char_length(q) < 2 then return json_build_object('found', false); end if;
  select usr.id, usr.minecraft_nickname, usr.is_whitelisted into u
  from public.users usr
  where usr.deleted_at is null and usr.status = 'ACCEPTED'
    and (lower(ltrim(coalesce(usr.minecraft_nickname, ''), '.')) = q or lower(coalesce(usr.telegram_username, '')) = q)
  limit 1;
  if not found then return json_build_object('found', false); end if;
  return json_build_object('found', true, 'member', true, 'nick', u.minecraft_nickname, 'whitelisted', coalesce(u.is_whitelisted, false),
    'clan', (select c.name from public.clan_members cm join public.clans c on c.id = cm.clan_id where cm.user_id = u.id limit 1));
end;
$function$;

create or replace function public.bot_public_project_stats() returns json
language plpgsql security definer set search_path='' as $function$
begin
  return json_build_object(
    'members', (select count(*) from public.users where status = 'ACCEPTED' and deleted_at is null),
    'whitelisted', (select count(*) from public.users where status = 'ACCEPTED' and deleted_at is null and is_whitelisted),
    'clans', (select count(*) from public.clans));
end;
$function$;

revoke all on function public.bot_public_player_lookup(text) from public, anon, authenticated;
grant execute on function public.bot_public_player_lookup(text) to service_role;
revoke all on function public.bot_public_project_stats() from public, anon, authenticated;
grant execute on function public.bot_public_project_stats() to service_role;
