-- ORVEX 3.0.0 / 0006 social and content: clans, events, polls, news, reports, support, pages and assistant knowledge.
create table social.clans (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 3 and 24),
  tag text not null check (tag ~ '^[A-Za-z0-9]{2,5}$'),
  owner_id uuid not null references core.members(id),
  created_at timestamptz not null default now()
);
create unique index clans_name_idx on social.clans (lower(name));
create unique index clans_tag_idx on social.clans (lower(tag));
create table social.clan_members (
  clan_id uuid not null references social.clans(id) on delete cascade,
  member_id uuid not null unique references core.members(id) on delete cascade,
  role text not null default 'member' check (role in ('owner', 'officer', 'member')),
  joined_at timestamptz not null default now(),
  primary key (clan_id, member_id)
);

create table social.events (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9-]{3,40}$'),
  title text not null,
  description text not null default '',
  starts_at timestamptz not null,
  ends_at timestamptz,
  entry_fee bigint not null default 0 check (entry_fee >= 0),
  prize_pool bigint not null default 0 check (prize_pool >= 0),
  status text not null default 'planned' check (status in ('planned', 'open', 'finished', 'cancelled')),
  created_by uuid references core.members(id)
);
create table social.event_entries (
  event_id uuid not null references social.events(id) on delete cascade,
  member_id uuid not null references core.members(id) on delete cascade,
  place integer,
  created_at timestamptz not null default now(),
  primary key (event_id, member_id)
);

create table social.polls (
  id uuid primary key default gen_random_uuid(),
  question text not null,
  options jsonb not null check (jsonb_typeof(options) = 'array' and jsonb_array_length(options) between 2 and 10),
  closes_at timestamptz not null,
  created_by uuid references core.members(id)
);
create table social.poll_votes (
  poll_id uuid not null references social.polls(id) on delete cascade,
  member_id uuid not null references core.members(id) on delete cascade,
  option_index integer not null check (option_index >= 0),
  primary key (poll_id, member_id)
);

create table social.news (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  body text not null,
  published_at timestamptz,
  author_id uuid references core.members(id),
  created_at timestamptz not null default now()
);

create table social.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references core.members(id) on delete cascade,
  target_name text not null,
  reason text not null check (char_length(reason) between 5 and 1000),
  status text not null default 'open' check (status in ('open', 'in_progress', 'closed')),
  handled_by uuid references core.members(id),
  resolution text,
  created_at timestamptz not null default now()
);
create table social.support_threads (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references core.members(id) on delete cascade,
  subject text not null,
  status text not null default 'open' check (status in ('open', 'answered', 'closed')),
  created_at timestamptz not null default now()
);
create table social.support_messages (
  id bigint generated always as identity primary key,
  thread_id uuid not null references social.support_threads(id) on delete cascade,
  author_id uuid not null references core.members(id),
  body text not null check (char_length(body) between 1 and 4000),
  created_at timestamptz not null default now()
);

create table content.pages (
  slug text primary key check (slug ~ '^[a-z0-9/-]{1,80}$'),
  kind text not null check (kind in ('rules', 'faq', 'wiki', 'guide')),
  title text not null,
  body text not null,
  published boolean not null default true,
  updated_at timestamptz not null default now(),
  updated_by uuid references core.members(id)
);
create table content.page_versions (
  id bigint generated always as identity primary key,
  slug text not null references content.pages(slug) on delete cascade,
  title text not null,
  body text not null,
  edited_by uuid references core.members(id),
  created_at timestamptz not null default now()
);
-- facts the assistant may state; each has a source and a date so it can be checked and expired
create table content.knowledge (
  id uuid primary key default gen_random_uuid(),
  topic text not null,
  fact text not null check (char_length(fact) between 5 and 1000),
  source text not null,
  valid_until date,
  created_at timestamptz not null default now()
);

alter table social.clans enable row level security;
alter table social.clan_members enable row level security;
alter table social.events enable row level security;
alter table social.event_entries enable row level security;
alter table social.polls enable row level security;
alter table social.poll_votes enable row level security;
alter table social.news enable row level security;
alter table social.reports enable row level security;
alter table social.support_threads enable row level security;
alter table social.support_messages enable row level security;
alter table content.pages enable row level security;
alter table content.page_versions enable row level security;
alter table content.knowledge enable row level security;

-- pages are public by design, read through one function; editing is a staff action with a version history
create or replace function public.pub_page(p_slug text) returns json
language sql stable security definer set search_path = '' as
$$ select coalesce((select json_build_object('success', true, 'slug', slug, 'kind', kind, 'title', title, 'body', body, 'updated_at', updated_at)
  from content.pages where slug = p_slug and published), core.json_error('NOT_FOUND')) $$;

create or replace function public.pub_pages(p_kind text default null) returns json
language sql stable security definer set search_path = '' as
$$ select json_build_object('success', true, 'items', coalesce((select json_agg(json_build_object('slug', slug, 'kind', kind, 'title', title) order by title)
  from content.pages where published and (p_kind is null or kind = p_kind)), '[]'::json)) $$;

create or replace function public.staff_save_page(p_slug text, p_kind text, p_title text, p_body text, p_published boolean default true) returns json
language plpgsql security definer set search_path = '' as
$$
declare me uuid := core.require('content.edit');
begin
  if p_kind not in ('rules', 'faq', 'wiki', 'guide') then return core.json_error('BAD_KIND'); end if;
  insert into content.pages(slug, kind, title, body, published, updated_by) values (p_slug, p_kind, p_title, p_body, p_published, me)
    on conflict (slug) do update set kind = excluded.kind, title = excluded.title, body = excluded.body, published = excluded.published, updated_at = now(), updated_by = me;
  insert into content.page_versions(slug, title, body, edited_by) values (p_slug, p_title, p_body, me);
  perform ops.audit(me, 'page.save', 'page', p_slug, null);
  return json_build_object('success', true);
end
$$;

-- what the assistant may say: published pages and unexpired knowledge, nothing about members
create or replace function public.svc_assistant_knowledge() returns json
language sql stable security definer set search_path = '' as
$$ select json_build_object('success', true,
  'facts', coalesce((select json_agg(json_build_object('topic', topic, 'fact', fact, 'source', source)) from content.knowledge where valid_until is null or valid_until >= current_date), '[]'::json),
  'pages', coalesce((select json_agg(json_build_object('slug', slug, 'title', title, 'body', left(body, 4000))) from content.pages where published), '[]'::json)) $$;

revoke all on all functions in schema social, content from public, anon, authenticated;
revoke all on function public.pub_page(text), public.pub_pages(text), public.staff_save_page(text, text, text, text, boolean), public.svc_assistant_knowledge() from public, anon, authenticated, service_role;
grant execute on function public.pub_page(text), public.pub_pages(text) to anon, authenticated, service_role;
grant execute on function public.staff_save_page(text, text, text, text, boolean) to authenticated;
grant execute on function public.svc_assistant_knowledge() to service_role;
