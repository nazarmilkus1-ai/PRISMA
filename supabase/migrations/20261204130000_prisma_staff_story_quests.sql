-- Staff control of seasonal events and weekly contracts (story chapters stay fixed in migrations: they gate the Nether and the End).
create or replace function public.staff_list_story_quests() returns jsonb
language plpgsql security definer set search_path='' as $function$
begin
  if not (select private.has_permission('event.manage'::text)) then raise exception 'FORBIDDEN'; end if;
  return coalesce((select jsonb_agg(to_jsonb(q) order by q.scope, q.sort, q.id) from public.story_quests q where q.scope in ('contract', 'season')), '[]'::jsonb);
end;
$function$;

create or replace function public.staff_manage_story_quest(
  p_action text, p_id text, p_scope text default null, p_title text default null, p_description text default null,
  p_kind text default null, p_target text default null, p_amount integer default null, p_reward_pp integer default null,
  p_starts_at timestamptz default null, p_ends_at timestamptz default null, p_active boolean default null
) returns jsonb
language plpgsql security definer set search_path='' as $function$
declare act text := upper(trim(coalesce(p_action, ''))); qid text := lower(trim(coalesce(p_id, '')));
begin
  if not (select private.has_permission('event.manage'::text)) then raise exception 'FORBIDDEN'; end if;
  if qid !~ '^[a-z0-9_]{3,48}$' then raise exception 'INVALID_ID'; end if;
  if act = 'CREATE' then
    if p_scope not in ('contract', 'season') then raise exception 'INVALID_SCOPE'; end if;
    if coalesce(char_length(trim(p_title)), 0) not between 2 and 80 then raise exception 'INVALID_TITLE'; end if;
    if coalesce(char_length(trim(p_description)), 0) not between 2 and 300 then raise exception 'INVALID_DESCRIPTION'; end if;
    if p_scope = 'season' and (p_starts_at is null or p_ends_at is null or p_ends_at <= p_starts_at) then raise exception 'INVALID_PERIOD'; end if;
    insert into public.story_quests(id, scope, chapter, sort, title, description, kind, target, amount, reward_pp, starts_at, ends_at, active)
    values (qid, p_scope, 0, 100, trim(p_title), trim(p_description), p_kind, upper(trim(p_target)), p_amount, least(greatest(coalesce(p_reward_pp, 0), 0), 100),
            p_starts_at, p_ends_at, coalesce(p_active, true));
  elsif act = 'UPDATE' then
    update public.story_quests set
      title = coalesce(nullif(trim(p_title), ''), title), description = coalesce(nullif(trim(p_description), ''), description),
      amount = coalesce(p_amount, amount), reward_pp = least(greatest(coalesce(p_reward_pp, reward_pp), 0), 100),
      starts_at = coalesce(p_starts_at, starts_at), ends_at = coalesce(p_ends_at, ends_at), active = coalesce(p_active, active)
    where id = qid and scope in ('contract', 'season');
    if not found then raise exception 'NOT_FOUND'; end if;
  else
    raise exception 'INVALID_ACTION';
  end if;
  return jsonb_build_object('success', true, 'id', qid);
end;
$function$;

revoke all on function public.staff_list_story_quests() from public, anon;
grant execute on function public.staff_list_story_quests() to authenticated;
revoke all on function public.staff_manage_story_quest(text,text,text,text,text,text,text,integer,integer,timestamptz,timestamptz,boolean) from public, anon;
grant execute on function public.staff_manage_story_quest(text,text,text,text,text,text,text,integer,integer,timestamptz,timestamptz,boolean) to authenticated;
