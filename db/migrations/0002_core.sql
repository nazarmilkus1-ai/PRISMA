-- ORVEX 3.0.0 / 0002 core: members, identities, link codes, roles and permissions, applications, sanctions.
create table core.members (
  id uuid primary key default gen_random_uuid(),
  display_name text not null check (char_length(display_name) between 2 and 32),
  status text not null default 'applicant' check (status in ('applicant', 'member')),
  locale text not null default 'ru',
  joined_at timestamptz,
  created_at timestamptz not null default now()
);
create unique index members_name_idx on core.members (lower(display_name));

create table core.identities (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references core.members(id) on delete cascade,
  kind text not null check (kind in ('web', 'telegram', 'minecraft_java', 'minecraft_bedrock')),
  external_id text not null check (char_length(external_id) between 1 and 64),
  created_at timestamptz not null default now(),
  unique (kind, external_id),
  unique (member_id, kind)
);

create table core.link_codes (
  code_hash text primary key,
  member_id uuid not null references core.members(id) on delete cascade,
  purpose text not null check (purpose in ('telegram', 'minecraft')),
  expires_at timestamptz not null,
  used_at timestamptz,
  created_at timestamptz not null default now()
);

create table core.roles (id text primary key, title text not null, rank integer not null);
create table core.permissions (id text primary key check (id ~ '^[a-z_]+\.[a-z_*]+$|^\*$'), description text not null);
create table core.role_permissions (
  role_id text not null references core.roles(id) on delete cascade,
  permission_id text not null references core.permissions(id) on delete cascade,
  primary key (role_id, permission_id)
);
create table core.member_roles (
  member_id uuid not null references core.members(id) on delete cascade,
  role_id text not null references core.roles(id) on delete cascade,
  granted_by uuid references core.members(id),
  created_at timestamptz not null default now(),
  primary key (member_id, role_id)
);

create table core.applications (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references core.members(id) on delete cascade,
  answers jsonb not null,
  status text not null default 'pending' check (status in ('pending', 'accepted', 'rejected')),
  reviewed_by uuid references core.members(id),
  reviewed_at timestamptz,
  note text,
  created_at timestamptz not null default now()
);
create unique index applications_one_pending_idx on core.applications (member_id) where status = 'pending';
create index applications_status_idx on core.applications (status, created_at);

create table core.sanctions (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references core.members(id) on delete cascade,
  kind text not null check (kind in ('warn', 'mute', 'ban')),
  reason text not null check (char_length(reason) between 3 and 500),
  issued_by uuid not null references core.members(id),
  expires_at timestamptz,
  revoked_at timestamptz,
  revoked_by uuid references core.members(id),
  created_at timestamptz not null default now()
);
create index sanctions_member_idx on core.sanctions (member_id, created_at desc);

alter table core.members enable row level security;
alter table core.identities enable row level security;
alter table core.link_codes enable row level security;
alter table core.roles enable row level security;
alter table core.permissions enable row level security;
alter table core.role_permissions enable row level security;
alter table core.member_roles enable row level security;
alter table core.applications enable row level security;
alter table core.sanctions enable row level security;

-- Resolves the website session to a member. Null when nobody is signed in or the user has not registered yet.
create or replace function core.caller() returns uuid
language sql stable security definer set search_path = '' as
$$ select member_id from core.identities where kind = 'web' and external_id = (select auth.uid())::text $$;

create or replace function core.has_permission(p_member uuid, p_perm text) returns boolean
language sql stable security definer set search_path = '' as
$$
  select exists (
    select 1 from core.member_roles mr join core.role_permissions rp on rp.role_id = mr.role_id
    where mr.member_id = p_member and rp.permission_id in ('*', p_perm)
  )
$$;

-- Returns the caller id or raises FORBIDDEN. Every staff_* function starts with this.
create or replace function core.require(p_perm text) returns uuid
language plpgsql stable security definer set search_path = '' as
$$
declare me uuid := core.caller();
begin
  if me is null or not core.has_permission(me, p_perm) then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;
  return me;
end
$$;

create or replace function core.is_banned(p_member uuid) returns boolean
language sql stable security definer set search_path = '' as
$$
  select exists (select 1 from core.sanctions s where s.member_id = p_member and s.kind = 'ban'
    and s.revoked_at is null and (s.expires_at is null or s.expires_at > now()))
$$;

create or replace function core.json_error(p_code text) returns json
language sql immutable set search_path = '' as
$$ select json_build_object('success', false, 'error', p_code) $$;

revoke all on all functions in schema core from public, anon, authenticated;

insert into core.roles(id, title, rank) values ('owner', 'Владелец', 100), ('admin', 'Администратор', 80), ('moderator', 'Модератор', 50), ('helper', 'Помощник', 20);
insert into core.permissions(id, description) values
  ('*', 'Всё'),
  ('applications.review', 'Рассматривать анкеты'),
  ('moderation.sanction', 'Выдавать и снимать санкции'),
  ('economy.adjust', 'Начислять и списывать PP'),
  ('members.view', 'Видеть список и карточки участников'),
  ('content.edit', 'Редактировать правила, вики, новости'),
  ('story.manage', 'Управлять сюжетом и сезонами'),
  ('settings.manage', 'Менять настройки и модули'),
  ('roles.manage', 'Выдавать роли');
insert into core.role_permissions(role_id, permission_id) values
  ('owner', '*'),
  ('admin', 'applications.review'), ('admin', 'moderation.sanction'), ('admin', 'economy.adjust'), ('admin', 'members.view'),
  ('admin', 'content.edit'), ('admin', 'story.manage'), ('admin', 'settings.manage'),
  ('moderator', 'applications.review'), ('moderator', 'moderation.sanction'), ('moderator', 'members.view'),
  ('helper', 'members.view');
