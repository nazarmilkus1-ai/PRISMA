-- ORVEX 3.0.0 / 0005 story: one objective engine for the campaign, weekly contracts and seasonal events.
-- The plugin reports raw facts (kill ZOMBIE, mine IRON_ORE, deliver DIAMOND, talk keeper); the database matches them to steps.
create table story.chapters (
  id integer primary key,
  title text not null,
  intro text not null default '',
  unlocks text,                       -- dimension or area opened when the chapter is reached, e.g. NETHER, THE_END
  sort integer not null default 0
);

create table story.seasons (
  id text primary key,
  title text not null,
  timezone text not null default 'UTC',
  starts_at timestamptz not null,
  ends_at timestamptz not null check (ends_at > starts_at)
);

create table story.quests (
  id text primary key,
  scope text not null check (scope in ('story', 'contract', 'season')),
  chapter_id integer references story.chapters(id),
  season_id text references story.seasons(id),
  period text not null default 'once' check (period in ('once', 'weekly')),
  sort integer not null default 0,
  title text not null,
  description text not null default '',
  reward_pp bigint not null default 0 check (reward_pp between 0 and 100000),
  reward_item text check (reward_item is null or reward_item ~ '^[A-Z0-9_]{3,64}$'),
  reward_item_amount integer not null default 0 check (reward_item_amount between 0 and 64),
  journal_entry text,
  active boolean not null default true,
  check ((scope = 'story') = (chapter_id is not null)),
  check ((scope = 'season') = (season_id is not null))
);

create table story.quest_steps (
  id text primary key,
  quest_id text not null references story.quests(id) on delete cascade,
  sort integer not null default 0,
  kind text not null check (kind in ('kill', 'mine', 'deliver', 'visit_dimension', 'visit_place', 'talk', 'find', 'puzzle', 'boss')),
  target text not null check (target ~ '^[A-Za-z0-9_%:-]{1,64}$'),
  amount integer not null default 1 check (amount between 1 and 5000),
  description text not null default ''
);
create index quest_steps_quest_idx on story.quest_steps (quest_id, sort);

create table story.member_state (
  member_id uuid primary key references core.members(id) on delete cascade,
  chapter integer not null default 1,
  updated_at timestamptz not null default now()
);

create table story.progress (
  member_id uuid not null references core.members(id) on delete cascade,
  step_id text not null references story.quest_steps(id) on delete cascade,
  period_key text not null default '-',
  count integer not null default 0,
  done_at timestamptz,
  primary key (member_id, step_id, period_key)
);

create table story.quest_done (
  member_id uuid not null references core.members(id) on delete cascade,
  quest_id text not null references story.quests(id) on delete cascade,
  period_key text not null default '-',
  done_at timestamptz not null default now(),
  primary key (member_id, quest_id, period_key)
);

create table story.journal_entries (
  id text primary key,
  chapter_id integer references story.chapters(id),
  title text not null,
  body text not null
);
create table story.member_journal (
  member_id uuid not null references core.members(id) on delete cascade,
  entry_id text not null references story.journal_entries(id) on delete cascade,
  found_at timestamptz not null default now(),
  primary key (member_id, entry_id)
);

alter table story.chapters enable row level security;
alter table story.seasons enable row level security;
alter table story.quests enable row level security;
alter table story.quest_steps enable row level security;
alter table story.member_state enable row level security;
alter table story.progress enable row level security;
alter table story.quest_done enable row level security;
alter table story.journal_entries enable row level security;
alter table story.member_journal enable row level security;

alter table story.quests add constraint quests_journal_fk foreign key (journal_entry) references story.journal_entries(id);

create or replace function story.period_key(p_period text) returns text
language sql stable security definer set search_path = '' as
$$ select case when p_period = 'weekly' then to_char(economy.today(), 'IYYY-"W"IW') else '-' end $$;

-- Is this quest playable for the member right now?
create or replace function story.quest_open(q story.quests, p_chapter integer) returns boolean
language sql stable security definer set search_path = '' as
$$
  select q.active and case q.scope
    when 'story' then q.chapter_id = p_chapter
    when 'contract' then true
    else exists (select 1 from story.seasons s where s.id = q.season_id and now() between s.starts_at and s.ends_at) end
$$;

-- Reports one fact. Returns what completed so the plugin can hand out items and show messages.
create or replace function public.svc_story_event(p_member uuid, p_kind text, p_target text, p_amount integer default 1) returns json
language plpgsql security definer set search_path = '' as
$$
declare ch integer; st record; q story.quests; pk text; newcount integer; done_quests jsonb := '[]'::jsonb; advanced integer; v_unlocks text; remaining integer; touched text[] := '{}'; qid text;
begin
  if not economy.is_member(p_member) then return core.json_error('NOT_A_MEMBER'); end if;
  if p_amount is null or p_amount < 1 or p_amount > 5000 then return core.json_error('BAD_AMOUNT'); end if;
  insert into story.member_state(member_id) values (p_member) on conflict do nothing;
  select chapter into ch from story.member_state where member_id = p_member for update;

  for st in
    select s.*, qq.id as qid2 from story.quest_steps s join story.quests qq on qq.id = s.quest_id
    where s.kind = p_kind and p_target like s.target order by s.quest_id, s.sort
  loop
    select * into q from story.quests where id = st.quest_id;
    continue when not story.quest_open(q, ch);
    pk := story.period_key(q.period);
    continue when exists (select 1 from story.quest_done where member_id = p_member and quest_id = q.id and period_key = pk);
    insert into story.progress(member_id, step_id, period_key) values (p_member, st.id, pk) on conflict do nothing;
    update story.progress set count = least(count + p_amount, st.amount), done_at = case when count + p_amount >= st.amount then coalesce(done_at, now()) else done_at end
      where member_id = p_member and step_id = st.id and period_key = pk and done_at is null returning count into newcount;
    if found and not (q.id = any (touched)) then touched := touched || q.id; end if;
  end loop;

  foreach qid in array touched loop
    select * into q from story.quests where id = qid;
    pk := story.period_key(q.period);
    select count(*) into remaining from story.quest_steps s
      where s.quest_id = qid and not exists (select 1 from story.progress p where p.member_id = p_member and p.step_id = s.id and p.period_key = pk and p.done_at is not null);
    if remaining = 0 then
      insert into story.quest_done(member_id, quest_id, period_key) values (p_member, qid, pk) on conflict do nothing;
      if found then
        if q.reward_pp > 0 then
          perform economy.post('quest:' || p_member || ':' || qid || ':' || pk, 'quest', qid, null, q.title,
            jsonb_build_array(jsonb_build_object('account', economy.account_of(p_member), 'delta', q.reward_pp),
                              jsonb_build_object('account', economy.system_account('treasury'), 'delta', -q.reward_pp)));
        end if;
        if q.journal_entry is not null then insert into story.member_journal(member_id, entry_id) values (p_member, q.journal_entry) on conflict do nothing; end if;
        done_quests := done_quests || jsonb_build_object('id', q.id, 'title', q.title, 'reward_pp', q.reward_pp, 'reward_item', q.reward_item, 'reward_item_amount', q.reward_item_amount);
        perform ops.emit('bot', 'story.quest_done', jsonb_build_object('member_id', p_member, 'quest', q.title, 'reward_pp', q.reward_pp), 'quest-done-' || p_member || '-' || qid || '-' || pk);
      end if;
    end if;
  end loop;

  -- the chapter is finished when every active story quest of it is done: move on and report what it opens
  advanced := null;
  if exists (select 1 from story.quests where scope = 'story' and chapter_id = ch and active)
     and not exists (select 1 from story.quests q2 where q2.scope = 'story' and q2.chapter_id = ch and q2.active
                     and not exists (select 1 from story.quest_done d where d.member_id = p_member and d.quest_id = q2.id)) then
    if exists (select 1 from story.chapters where id = ch + 1) then
      update story.member_state set chapter = ch + 1, updated_at = now() where member_id = p_member;
      advanced := ch + 1;
      select c.unlocks into v_unlocks from story.chapters c where c.id = ch + 1;
      perform ops.emit('plugin', 'story.chapter', jsonb_build_object('member_id', p_member, 'chapter', ch + 1, 'unlocks', v_unlocks), 'chapter-' || p_member || '-' || (ch + 1));
    end if;
  end if;
  return json_build_object('success', true, 'completed', done_quests, 'chapter_advanced_to', advanced, 'unlocks', v_unlocks);
end
$$;

create or replace function public.app_story_status() returns json
language plpgsql stable security definer set search_path = '' as
$$
declare me uuid := core.caller(); ch integer;
begin
  if me is null or not economy.is_member(me) then return core.json_error('NOT_A_MEMBER'); end if;
  select chapter into ch from story.member_state where member_id = me;
  ch := coalesce(ch, 1);
  return json_build_object('success', true, 'chapter', ch,
    'chapter_title', (select title from story.chapters where id = ch),
    'quests', coalesce((
      select json_agg(json_build_object('id', q.id, 'scope', q.scope, 'title', q.title, 'description', q.description, 'reward_pp', q.reward_pp,
        'done', exists (select 1 from story.quest_done d where d.member_id = me and d.quest_id = q.id and d.period_key = story.period_key(q.period)),
        'steps', (select json_agg(json_build_object('description', s.description, 'kind', s.kind, 'amount', s.amount,
            'count', coalesce((select p.count from story.progress p where p.member_id = me and p.step_id = s.id and p.period_key = story.period_key(q.period)), 0)) order by s.sort)
          from story.quest_steps s where s.quest_id = q.id)) order by q.scope, q.sort)
      from story.quests q where story.quest_open(q, ch)), '[]'::json),
    'journal', coalesce((select json_agg(json_build_object('id', e.id, 'title', e.title, 'body', e.body) order by j.found_at)
                         from story.member_journal j join story.journal_entries e on e.id = j.entry_id where j.member_id = me), '[]'::json));
end
$$;

revoke all on all functions in schema story from public, anon, authenticated;
revoke all on function public.svc_story_event(uuid, text, text, integer), public.app_story_status() from public, anon, authenticated, service_role;
grant execute on function public.svc_story_event(uuid, text, text, integer) to service_role;
grant execute on function public.app_story_status() to authenticated;
