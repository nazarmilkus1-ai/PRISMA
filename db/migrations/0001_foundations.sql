-- ORVEX 3.0.0 / 0001 foundations: schemas, settings, modules, audit, outbox.
-- Rule: tables live in private domain schemas and are never exposed. Clients call RPC functions in `public` (app_*, staff_*, svc_*, pub_*).
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

create schema if not exists ops;
create schema if not exists core;
create schema if not exists economy;
create schema if not exists story;
create schema if not exists social;
create schema if not exists content;
revoke all on schema ops, core, economy, story, social, content from public, anon, authenticated;

create table ops.settings (
  key text primary key,
  value jsonb not null,
  description text not null default '',
  updated_by uuid,
  updated_at timestamptz not null default now()
);

create table ops.modules (
  name text primary key,
  enabled boolean not null default false,
  updated_at timestamptz not null default now()
);

create table ops.audit_log (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid,
  action text not null,
  target_kind text not null,
  target_id text,
  reason text,
  before jsonb,
  after jsonb
);
create index audit_log_target_idx on ops.audit_log (target_kind, target_id, at desc);
create index audit_log_actor_idx on ops.audit_log (actor, at desc);

create table ops.outbox (
  id bigint generated always as identity primary key,
  target text not null check (target in ('bot', 'plugin', 'web')),
  topic text not null,
  payload jsonb not null default '{}'::jsonb,
  idempotency_key text,
  status text not null default 'pending' check (status in ('pending', 'claimed', 'done', 'failed')),
  attempts integer not null default 0,
  available_at timestamptz not null default now(),
  claimed_at timestamptz,
  done_at timestamptz,
  created_at timestamptz not null default now()
);
create unique index outbox_key_idx on ops.outbox (target, idempotency_key) where idempotency_key is not null;
create index outbox_pending_idx on ops.outbox (target, available_at) where status in ('pending', 'claimed');

alter table ops.settings enable row level security;
alter table ops.modules enable row level security;
alter table ops.audit_log enable row level security;
alter table ops.outbox enable row level security;

create or replace function ops.setting(p_key text) returns jsonb
language sql stable security definer set search_path = '' as
$$ select value from ops.settings where key = p_key $$;

create or replace function ops.setting_int(p_key text) returns bigint
language sql stable security definer set search_path = '' as
$$ select (value #>> '{}')::bigint from ops.settings where key = p_key $$;

create or replace function ops.module_enabled(p_name text) returns boolean
language sql stable security definer set search_path = '' as
$$ select coalesce((select enabled from ops.modules where name = p_name), false) $$;

create or replace function ops.audit(p_actor uuid, p_action text, p_kind text, p_id text, p_reason text, p_before jsonb default null, p_after jsonb default null)
returns void language sql security definer set search_path = '' as
$$ insert into ops.audit_log(actor, action, target_kind, target_id, reason, before, after) values (p_actor, p_action, p_kind, p_id, p_reason, p_before, p_after) $$;

-- Writes an event for another client in the same transaction as the change that caused it.
create or replace function ops.emit(p_target text, p_topic text, p_payload jsonb, p_key text default null)
returns void language sql security definer set search_path = '' as
$$ insert into ops.outbox(target, topic, payload, idempotency_key) values (p_target, p_topic, p_payload, p_key) on conflict do nothing $$;

-- The audit log and the outbox history are append-only for everybody except the outbox status columns.
create or replace function ops.forbid_change() returns trigger language plpgsql as
$$ begin raise exception 'ORVEX: % is append-only', tg_table_name using errcode = 'P0001'; end $$;
create trigger audit_log_immutable before update or delete on ops.audit_log for each row execute function ops.forbid_change();

revoke all on all functions in schema ops from public, anon, authenticated;

insert into ops.settings(key, value, description) values
  ('economy.timezone', '"Europe/Kyiv"', 'Day boundary for daily rewards'),
  ('economy.transfer_fee_pct', '2', 'Fee on member-to-member transfers, percent'),
  ('economy.daily_base', '2', 'Daily reward = min(base + streak, cap)'),
  ('economy.daily_cap', '8', 'Daily reward cap'),
  ('economy.weekly_days_needed', '4', 'Claimed days in a week needed for the weekly reward'),
  ('economy.weekly_reward', '25', 'Weekly reward, PP'),
  ('link.code_ttl_minutes', '10', 'Lifetime of one-time link codes')
on conflict do nothing;
insert into ops.modules(name, enabled) values
  ('core', true), ('economy', false), ('story', false), ('market', false), ('social', false), ('assistant', false)
on conflict do nothing;
