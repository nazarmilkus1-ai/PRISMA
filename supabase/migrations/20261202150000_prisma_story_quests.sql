-- PRISMA story, weekly contracts and seasonal events share one objective engine (PP economy, stage 5).
-- The plugin only reports raw events (kill:ZOMBIE, mine:IRON_ORE, visit:NETHER); the database matches them to active quests.
-- Story chapters unlock the Nether (chapter 4) and the End (chapter 6). Rewards are one-time and small by design.

create table if not exists public.story_quests (
  id text primary key,
  scope text not null check (scope in ('story', 'contract', 'season')),
  chapter integer not null default 0,
  sort integer not null default 0,
  title text not null,
  description text not null,
  kind text not null check (kind in ('kill', 'mine', 'deliver', 'visit')),
  target text not null check (target ~ '^[A-Z0-9_%]{1,64}$'),
  amount integer not null check (amount between 1 and 5000),
  reward_pp integer not null default 0 check (reward_pp between 0 and 1000),
  reward_item text check (reward_item is null or reward_item ~ '^[A-Z0-9_]{3,64}$'),
  reward_item_amount integer not null default 0 check (reward_item_amount between 0 and 64),
  starts_at timestamptz,
  ends_at timestamptz,
  active boolean not null default true
);
create table if not exists public.story_state (
  user_id uuid primary key references public.users(id) on delete cascade,
  chapter integer not null default 1,
  updated_at timestamptz not null default now()
);
create table if not exists public.story_progress (
  user_id uuid not null references public.users(id) on delete cascade,
  quest_id text not null references public.story_quests(id) on delete cascade,
  period_key text not null default '-',
  progress integer not null default 0,
  completed boolean not null default false,
  claimed boolean not null default false,
  updated_at timestamptz not null default now(),
  primary key (user_id, quest_id, period_key)
);
alter table public.story_quests enable row level security;
alter table public.story_state enable row level security;
alter table public.story_progress enable row level security;
revoke all on public.story_quests, public.story_state, public.story_progress from public, anon, authenticated;
grant select, insert, update on public.story_quests, public.story_state, public.story_progress to service_role;

insert into public.story_quests(id, scope, chapter, sort, title, description, kind, target, amount, reward_pp, reward_item, reward_item_amount, starts_at, ends_at) values
  ('ch1_logs', 'story', 1, 1, 'Первые брёвна', 'Хранитель Призмы: «Мир разбит на осколки. Начни с простого — принеси дерево.»', 'mine', '%_LOG', 32, 5, null, 0, null, null),
  ('ch1_zombie', 'story', 1, 2, 'Ночные гости', 'С наступлением ночи просыпаются те, кто хранит осколки. Победи 10 зомби.', 'kill', 'ZOMBIE', 10, 5, null, 0, null, null),
  ('ch1_stone', 'story', 1, 3, 'Фундамент', 'Отдай Хранителю 32 булыжника, и он построит тебе первый кристаллический алтарь.', 'deliver', 'COBBLESTONE', 32, 5, 'BREAD', 8, null, null),
  ('ch2_iron', 'story', 2, 1, 'Железо под ногами', 'Алтарь откликнулся на твою работу. Теперь железо: добудь 24 руды.', 'mine', '%IRON_ORE', 24, 10, null, 0, null, null),
  ('ch2_coal', 'story', 2, 2, 'Огонь для горна', 'Нужен уголь для плавки: 16 блоков угольной руды.', 'mine', '%COAL_ORE', 16, 5, null, 0, null, null),
  ('ch2_skeleton', 'story', 2, 3, 'Костяные стражи', 'В пещерах бродят скелеты, охраняющие след осколка. Победи 5.', 'kill', 'SKELETON', 5, 10, null, 0, null, null),
  ('ch2_ingot', 'story', 2, 4, 'Слиток памяти', 'Отдай 16 железных слитков: Хранитель скуёт ключ к следующему этапу.', 'deliver', 'IRON_INGOT', 16, 15, null, 0, null, null),
  ('ch3_diamond', 'story', 3, 1, 'Свет алмаза', 'Осколок отзывается на алмазы. Отдай 6 алмазов.', 'deliver', 'DIAMOND', 6, 20, null, 0, null, null),
  ('ch3_obsidian', 'story', 3, 2, 'Чёрное стекло', 'Добудь 10 обсидиана для рамки врат.', 'mine', 'OBSIDIAN', 10, 20, null, 0, null, null),
  ('ch3_flint', 'story', 3, 3, 'Искра', 'Для врат нужна искра: отдай огниво.', 'deliver', 'FLINT_AND_STEEL', 1, 10, null, 0, null, null),
  ('ch4_nether', 'story', 4, 1, 'За порогом', 'Врата открыты. Войди в Нижний мир: тот, кто хранил осколок, ушёл туда.', 'visit', 'NETHER', 1, 20, null, 0, null, null),
  ('ch4_piglin', 'story', 4, 2, 'Падшие воины', 'Нижний мир полон тех, кого осколок когда-то спас. Победи 15 свинозомби.', 'kill', 'ZOMBIFIED_PIGLIN', 15, 20, null, 0, null, null),
  ('ch4_rod', 'story', 4, 3, 'Огненные стержни', 'Принеси 8 огненных стержней из крепости.', 'deliver', 'BLAZE_ROD', 8, 30, null, 0, null, null),
  ('ch4_debris', 'story', 4, 4, 'Древние обломки', 'Добудь 2 древних обломка: из них куётся броня, помнящая осколок.', 'mine', 'ANCIENT_DEBRIS', 2, 30, null, 0, null, null),
  ('ch5_enderman', 'story', 5, 1, 'Странники', 'Эндермены видели Край до его падения. Победи 10.', 'kill', 'ENDERMAN', 10, 20, null, 0, null, null),
  ('ch5_pearl', 'story', 5, 2, 'Жемчуг пути', 'Отдай 12 жемчужин Края.', 'deliver', 'ENDER_PEARL', 12, 30, null, 0, null, null),
  ('ch5_eye', 'story', 5, 3, 'Око', 'Отдай 12 Очей Края: так откроется последний путь.', 'deliver', 'ENDER_EYE', 12, 40, null, 0, null, null),
  ('ch6_end', 'story', 6, 1, 'Край', 'Войди в Край. Там последний осколок и тот, кто его украл.', 'visit', 'THE_END', 1, 30, null, 0, null, null),
  ('ch6_dragon', 'story', 6, 2, 'Хозяин Края', 'Победи Дракона Края.', 'kill', 'ENDER_DRAGON', 1, 150, 'ENDER_CHEST', 1, null, null),
  ('ch7_wither', 'story', 7, 1, 'Эхо прошлого', 'Дракон лишь страж. Тень того, кто разбил Призму, — Иссушитель. Победи его.', 'kill', 'WITHER', 1, 100, null, 0, null, null),
  ('ch7_star', 'story', 7, 2, 'Звезда Хранителя', 'Отдай Звезду Незера: Хранитель соберёт Призму воедино.', 'deliver', 'NETHER_STAR', 1, 50, null, 0, null, null),
  ('wk_zombie', 'contract', 0, 1, 'Контракт: нежить', 'Недельный контракт: победи 60 зомби.', 'kill', 'ZOMBIE', 60, 10, null, 0, null, null),
  ('wk_hostile', 'contract', 0, 2, 'Контракт: патруль', 'Недельный контракт: победи 150 враждебных мобов.', 'kill', 'HOSTILE', 150, 15, null, 0, null, null),
  ('wk_ore', 'contract', 0, 3, 'Контракт: шахта', 'Недельный контракт: добудь 100 блоков руды.', 'mine', '%_ORE', 100, 15, null, 0, null, null),
  ('ev_winter_hunt', 'season', 0, 1, 'Зимняя охота', 'Зимний фестиваль: победи 200 враждебных мобов до 10 января.', 'kill', 'HOSTILE', 200, 40, 'COOKIE', 32, '2026-12-01'::timestamptz, '2027-01-10'::timestamptz),
  ('ev_winter_snow', 'season', 0, 2, 'Снежный запас', 'Зимний фестиваль: отдай 64 снежных блока.', 'deliver', 'SNOW_BLOCK', 64, 25, null, 0, '2026-12-01'::timestamptz, '2027-01-10'::timestamptz)
on conflict (id) do nothing;

create or replace function private.story_period(p_scope text) returns text
language sql stable set search_path='' as $$
  select case when p_scope = 'contract' then to_char(private.pp_today(), 'IYYY-"W"IW') else '-' end
$$;
revoke all on function private.story_period(text) from public, anon, authenticated;

create or replace function private.story_status(p_user uuid) returns json
language plpgsql security definer set search_path='' as $function$
declare ch integer;
begin
  insert into public.story_state(user_id) values (p_user) on conflict do nothing;
  select chapter into ch from public.story_state where user_id = p_user;
  return json_build_object('success', true, 'chapter', ch, 'nether', ch >= 4, 'end', ch >= 6, 'finished', ch > 7,
    'quests', coalesce((select json_agg(x order by x.ord) from (
      select q.id, q.scope, q.title, q.description, q.kind, q.target, q.amount, q.reward_pp, q.reward_item, q.reward_item_amount,
             q.ends_at, coalesce(p.progress, 0) as progress, coalesce(p.completed, false) as completed, coalesce(p.claimed, false) as claimed,
             (case q.scope when 'story' then 1 when 'contract' then 2 else 3 end) * 1000 + q.sort as ord
      from public.story_quests q
      left join public.story_progress p on p.user_id = p_user and p.quest_id = q.id and p.period_key = private.story_period(q.scope)
      where q.active and (
        (q.scope = 'story' and q.chapter = ch) or q.scope = 'contract'
        or (q.scope = 'season' and now() between q.starts_at and q.ends_at))
    ) x), '[]'::json),
    'keys', coalesce((select json_agg(distinct q.kind || ':' || q.target)
      from public.story_quests q
      left join public.story_progress p on p.user_id = p_user and p.quest_id = q.id and p.period_key = private.story_period(q.scope)
      where q.active and q.kind <> 'deliver' and not coalesce(p.completed, false) and (
        (q.scope = 'story' and q.chapter = ch) or q.scope = 'contract'
        or (q.scope = 'season' and now() between q.starts_at and q.ends_at))), '[]'::json));
end;
$function$;
revoke all on function private.story_status(uuid) from public, anon, authenticated;

create or replace function public.mc_story_status(p_user_id uuid) returns json
language plpgsql security definer set search_path='' as $function$
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  return private.story_status(p_user_id);
end;
$function$;

-- p_events: [{"key":"kill:ZOMBIE","n":3}, ...]. Returns the refreshed status plus the titles completed by this batch.
create or replace function public.mc_story_progress(p_user_id uuid, p_events jsonb) returns json
language plpgsql security definer set search_path='' as $function$
declare ev jsonb; q record; ch integer; done text[] := '{}'; n integer; per text; new_progress integer;
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  insert into public.story_state(user_id) values (p_user_id) on conflict do nothing;
  select chapter into ch from public.story_state where user_id = p_user_id;
  if jsonb_typeof(p_events) = 'array' then
    for ev in select * from jsonb_array_elements(p_events) limit 50 loop
      n := least(greatest(coalesce((ev->>'n')::integer, 0), 0), 500);
      if n = 0 or (ev->>'key') is null then continue; end if;
      for q in select * from public.story_quests sq
               where sq.active and sq.kind <> 'deliver' and (ev->>'key') like (sq.kind || ':' || sq.target)
                 and ((sq.scope = 'story' and sq.chapter = ch) or sq.scope = 'contract'
                      or (sq.scope = 'season' and now() between sq.starts_at and sq.ends_at)) loop
        per := private.story_period(q.scope);
        insert into public.story_progress(user_id, quest_id, period_key) values (p_user_id, q.id, per) on conflict do nothing;
        update public.story_progress p
           set progress = least(p.progress + n, q.amount), completed = (p.progress + n >= q.amount), updated_at = now()
         where p.user_id = p_user_id and p.quest_id = q.id and p.period_key = per and not p.completed
        returning p.progress into new_progress;
        if new_progress is not null and new_progress >= q.amount then done := done || q.title; end if;
        new_progress := null;
      end loop;
    end loop;
  end if;
  return (select (private.story_status(p_user_id)::jsonb || jsonb_build_object('completed', to_jsonb(done)))::json);
end;
$function$;

create or replace function public.mc_story_deliver(p_user_id uuid, p_quest_id text, p_qty integer) returns json
language plpgsql security definer set search_path='' as $function$
declare q public.story_quests%rowtype; ch integer; per text; cur integer; accepted integer;
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  insert into public.story_state(user_id) values (p_user_id) on conflict do nothing;
  select chapter into ch from public.story_state where user_id = p_user_id;
  select * into q from public.story_quests where id = p_quest_id and active and kind = 'deliver'
     and ((scope = 'story' and chapter = ch) or scope = 'contract' or (scope = 'season' and now() between starts_at and ends_at));
  if not found then return json_build_object('success', false, 'error', 'QUEST_UNAVAILABLE'); end if;
  per := private.story_period(q.scope);
  insert into public.story_progress(user_id, quest_id, period_key) values (p_user_id, q.id, per) on conflict do nothing;
  select progress into cur from public.story_progress where user_id = p_user_id and quest_id = q.id and period_key = per and not completed for update;
  if not found then return json_build_object('success', false, 'error', 'ALREADY_DONE'); end if;
  accepted := least(greatest(coalesce(p_qty, 0), 0), q.amount - cur);
  update public.story_progress set progress = cur + accepted, completed = (cur + accepted >= q.amount), updated_at = now()
   where user_id = p_user_id and quest_id = q.id and period_key = per;
  return json_build_object('success', true, 'accepted', accepted, 'done', cur + accepted >= q.amount, 'material', q.target);
end;
$function$;

create or replace function public.mc_story_claim(p_user_id uuid, p_quest_id text) returns json
language plpgsql security definer set search_path='' as $function$
declare q public.story_quests%rowtype; per text; ch integer; bal bigint := 0; up boolean := false; items json := '[]'::json;
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  select * into q from public.story_quests where id = p_quest_id and active;
  if not found then return json_build_object('success', false, 'error', 'QUEST_UNAVAILABLE'); end if;
  per := private.story_period(q.scope);
  perform 1 from public.story_progress where user_id = p_user_id and quest_id = q.id and period_key = per and completed and not claimed for update;
  if not found then return json_build_object('success', false, 'error', 'NOT_CLAIMABLE'); end if;
  if q.reward_pp > 0 then
    bal := private.pp_apply(p_user_id, q.reward_pp, 'quest', q.id || ':' || per, q.title);
  end if;
  update public.story_progress set claimed = true, updated_at = now() where user_id = p_user_id and quest_id = q.id and period_key = per;
  if q.reward_item is not null and q.reward_item_amount > 0 then
    items := json_build_array(json_build_object('material', q.reward_item, 'amount', q.reward_item_amount));
  end if;
  if q.scope = 'story' then
    select chapter into ch from public.story_state where user_id = p_user_id for update;
    if ch = q.chapter and not exists (
      select 1 from public.story_quests sq
      left join public.story_progress p on p.user_id = p_user_id and p.quest_id = sq.id and p.period_key = '-'
      where sq.active and sq.scope = 'story' and sq.chapter = ch and not coalesce(p.claimed, false)) then
      update public.story_state set chapter = ch + 1, updated_at = now() where user_id = p_user_id;
      up := true;
    end if;
  end if;
  return json_build_object('success', true, 'paid', q.reward_pp, 'balance', bal, 'items', items, 'chapter_up', up, 'title', q.title);
end;
$function$;
revoke all on function public.mc_story_status(uuid) from public, anon, authenticated;
grant execute on function public.mc_story_status(uuid) to service_role;
revoke all on function public.mc_story_progress(uuid,jsonb) from public, anon, authenticated;
grant execute on function public.mc_story_progress(uuid,jsonb) to service_role;
revoke all on function public.mc_story_deliver(uuid,text,integer) from public, anon, authenticated;
grant execute on function public.mc_story_deliver(uuid,text,integer) to service_role;
revoke all on function public.mc_story_claim(uuid,text) from public, anon, authenticated;
grant execute on function public.mc_story_claim(uuid,text) to service_role;
