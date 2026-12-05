-- ORVEX 3.0.0 / 0004 economy: PP accounts with a double-entry ledger, idempotent postings, rewards, transfers.
create table economy.accounts (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('member', 'treasury', 'bank_pool', 'fees')),
  member_id uuid unique references core.members(id) on delete restrict,
  balance bigint not null default 0,
  created_at timestamptz not null default now(),
  check ((kind = 'member') = (member_id is not null)),
  check (kind not in ('member', 'bank_pool') or balance >= 0)
);
create unique index accounts_singleton_idx on economy.accounts (kind) where kind <> 'member';

create table economy.transactions (
  id uuid primary key default gen_random_uuid(),
  idem_key text not null unique,
  kind text not null,
  ref text,
  actor uuid,
  note text,
  created_at timestamptz not null default now()
);

create table economy.ledger (
  id bigint generated always as identity primary key,
  tx_id uuid not null references economy.transactions(id),
  account_id uuid not null references economy.accounts(id),
  delta bigint not null check (delta <> 0),
  balance_after bigint not null,
  created_at timestamptz not null default now()
);
create index ledger_account_idx on economy.ledger (account_id, id desc);
create index ledger_tx_idx on economy.ledger (tx_id);

create table economy.reward_claims (
  member_id uuid not null references core.members(id) on delete cascade,
  kind text not null check (kind in ('daily', 'weekly')),
  day date not null,
  streak integer not null default 1,
  amount bigint not null,
  created_at timestamptz not null default now(),
  primary key (member_id, kind, day)
);

alter table economy.accounts enable row level security;
alter table economy.transactions enable row level security;
alter table economy.ledger enable row level security;
alter table economy.reward_claims enable row level security;

create trigger ledger_immutable before update or delete on economy.ledger for each row execute function ops.forbid_change();
create trigger transactions_immutable before update or delete on economy.transactions for each row execute function ops.forbid_change();

insert into economy.accounts(kind) values ('treasury'), ('bank_pool'), ('fees');

create or replace function economy.account_of(p_member uuid) returns uuid
language plpgsql security definer set search_path = '' as
$$
declare acc uuid;
begin
  select id into acc from economy.accounts where member_id = p_member;
  if acc is null then
    insert into economy.accounts(kind, member_id) values ('member', p_member) on conflict (member_id) do nothing;
    select id into acc from economy.accounts where member_id = p_member;
  end if;
  return acc;
end
$$;

create or replace function economy.system_account(p_kind text) returns uuid
language sql stable security definer set search_path = '' as
$$ select id from economy.accounts where kind = p_kind $$;

-- The only way to move PP. legs = [{"account": uuid, "delta": int}, ...]; the sum must be zero.
-- A repeated idem_key returns the original transaction and changes nothing.
create or replace function economy.post(p_key text, p_kind text, p_ref text, p_actor uuid, p_note text, p_legs jsonb)
returns json language plpgsql security definer set search_path = '' as
$$
declare tx uuid; leg record; total bigint; acc economy.accounts; new_balance bigint;
begin
  select id into tx from economy.transactions where idem_key = p_key;
  if tx is not null then return json_build_object('success', true, 'tx', tx, 'replayed', true); end if;

  select coalesce(sum((l->>'delta')::bigint), 0) into total from jsonb_array_elements(p_legs) l;
  if total <> 0 or jsonb_array_length(p_legs) < 2 then raise exception 'UNBALANCED_TRANSACTION'; end if;

  insert into economy.transactions(idem_key, kind, ref, actor, note) values (p_key, p_kind, p_ref, p_actor, p_note)
    on conflict (idem_key) do nothing returning id into tx;
  if tx is null then
    select id into tx from economy.transactions where idem_key = p_key;
    return json_build_object('success', true, 'tx', tx, 'replayed', true);
  end if;

  -- lock accounts in a fixed order so concurrent postings cannot deadlock
  for leg in select (l->>'account')::uuid as account, (l->>'delta')::bigint as delta
             from jsonb_array_elements(p_legs) l order by (l->>'account')::uuid loop
    select * into acc from economy.accounts where id = leg.account for update;
    if not found then raise exception 'NO_SUCH_ACCOUNT'; end if;
    new_balance := acc.balance + leg.delta;
    if new_balance < 0 and acc.kind in ('member', 'bank_pool') then raise exception 'INSUFFICIENT_FUNDS'; end if;
    update economy.accounts set balance = new_balance where id = acc.id;
    insert into economy.ledger(tx_id, account_id, delta, balance_after) values (tx, acc.id, leg.delta, new_balance);
  end loop;
  return json_build_object('success', true, 'tx', tx, 'replayed', false);
end
$$;

create or replace function economy.today() returns date
language sql stable security definer set search_path = '' as
$$ select (now() at time zone coalesce(ops.setting('economy.timezone') #>> '{}', 'UTC'))::date $$;

create or replace function economy.is_member(p_member uuid) returns boolean
language sql stable security definer set search_path = '' as
$$ select exists (select 1 from core.members where id = p_member and status = 'member') $$;

create or replace function economy.week_days(p_member uuid, p_today date) returns integer
language sql stable security definer set search_path = '' as
$$ select count(*)::int from economy.reward_claims where member_id = p_member and kind = 'daily' and day >= date_trunc('week', p_today)::date and day <= p_today $$;

create or replace function economy.reward_status(p_member uuid) returns json
language plpgsql stable security definer set search_path = '' as
$$
declare today date := economy.today(); v_last integer; v_streak integer; base bigint := ops.setting_int('economy.daily_base');
        cap bigint := ops.setting_int('economy.daily_cap'); needed bigint := ops.setting_int('economy.weekly_days_needed'); days integer;
        claimed_today boolean;
begin
  select r.streak into v_last from economy.reward_claims r where r.member_id = p_member and r.kind = 'daily' and r.day = today - 1;
  select r.streak into v_streak from economy.reward_claims r where r.member_id = p_member and r.kind = 'daily' and r.day = today;
  claimed_today := v_streak is not null;
  v_streak := coalesce(v_streak, coalesce(v_last, 0) + 1);
  days := economy.week_days(p_member, today);
  return json_build_object('daily_available', not claimed_today, 'daily_reward', least(base + v_streak, cap), 'streak', v_streak,
    'week_days', days, 'weekly_needed', needed,
    'weekly_available', days >= needed and not exists (select 1 from economy.reward_claims c where c.member_id = p_member and c.kind = 'weekly' and c.day = date_trunc('week', today)::date),
    'weekly_reward', ops.setting_int('economy.weekly_reward'));
end
$$;

revoke all on all functions in schema economy from public, anon, authenticated;

-- RPC ---------------------------------------------------------------------------------------------------------------

create or replace function public.app_pp_summary() returns json
language plpgsql stable security definer set search_path = '' as
$$
declare me uuid := core.caller(); acc uuid;
begin
  if me is null then return core.json_error('NOT_REGISTERED'); end if;
  select id into acc from economy.accounts where member_id = me;
  return json_build_object('success', true,
    'balance', coalesce((select balance from economy.accounts where id = acc), 0),
    'rewards', economy.reward_status(me),
    'history', coalesce((select json_agg(x) from (
        select l.delta, l.balance_after, t.kind, t.note, l.created_at from economy.ledger l join economy.transactions t on t.id = l.tx_id
        where l.account_id = acc order by l.id desc limit 10) x), '[]'::json));
end
$$;

create or replace function public.app_pp_send(p_to_name text, p_amount bigint, p_key text) returns json
language plpgsql security definer set search_path = '' as
$$
declare me uuid := core.caller(); target uuid; fee bigint; pct bigint := coalesce(ops.setting_int('economy.transfer_fee_pct'), 0); res json;
begin
  if me is null or not economy.is_member(me) then return core.json_error('NOT_A_MEMBER'); end if;
  if p_amount is null or p_amount < 1 then return core.json_error('BAD_AMOUNT'); end if;
  if p_key is null or char_length(p_key) < 8 then return core.json_error('BAD_KEY'); end if;
  select id into target from core.members where lower(display_name) = lower(btrim(p_to_name)) and status = 'member';
  if target is null then return core.json_error('NO_SUCH_MEMBER'); end if;
  if target = me then return core.json_error('SELF_TRANSFER'); end if;
  fee := floor(p_amount * pct / 100.0);
  res := economy.post('send:' || me || ':' || p_key, 'transfer', target::text, me, null,
    jsonb_build_array(jsonb_build_object('account', economy.account_of(me), 'delta', -p_amount),
                      jsonb_build_object('account', economy.account_of(target), 'delta', p_amount - fee))
    || case when fee > 0 then jsonb_build_array(jsonb_build_object('account', economy.system_account('fees'), 'delta', fee)) else '[]'::jsonb end);
  return res;
exception when others then
  if sqlerrm = 'INSUFFICIENT_FUNDS' then return core.json_error('INSUFFICIENT_FUNDS'); end if;
  raise;
end
$$;

create or replace function public.staff_pp_adjust(p_member uuid, p_delta bigint, p_reason text) returns json
language plpgsql security definer set search_path = '' as
$$
declare me uuid := core.require('economy.adjust'); res json; acc uuid; t uuid := economy.system_account('treasury');
begin
  if p_delta is null or p_delta = 0 then return core.json_error('BAD_AMOUNT'); end if;
  if p_reason is null or char_length(btrim(p_reason)) < 3 then return core.json_error('REASON_REQUIRED'); end if;
  if not exists (select 1 from core.members where id = p_member) then return core.json_error('NOT_FOUND'); end if;
  acc := economy.account_of(p_member);
  res := economy.post('adjust:' || gen_random_uuid(), 'adjust', null, me, p_reason,
    jsonb_build_array(jsonb_build_object('account', acc, 'delta', p_delta), jsonb_build_object('account', t, 'delta', -p_delta)));
  perform ops.audit(me, 'economy.adjust', 'member', p_member::text, p_reason, null, jsonb_build_object('delta', p_delta));
  return res;
exception when others then
  if sqlerrm = 'INSUFFICIENT_FUNDS' then return core.json_error('INSUFFICIENT_FUNDS'); end if;
  raise;
end
$$;

-- Called by the plugin when the member claims in game. The database decides the amount and the day.
create or replace function public.svc_claim_daily(p_member uuid) returns json
language plpgsql security definer set search_path = '' as
$$
declare today date := economy.today(); st json; amount bigint; streak integer;
begin
  if not economy.is_member(p_member) then return core.json_error('NOT_A_MEMBER'); end if;
  if exists (select 1 from economy.reward_claims where member_id = p_member and kind = 'daily' and day = today) then return core.json_error('ALREADY_CLAIMED'); end if;
  st := economy.reward_status(p_member);
  amount := (st->>'daily_reward')::bigint; streak := (st->>'streak')::int;
  perform economy.post('daily:' || p_member || ':' || today, 'daily', today::text, null, null,
    jsonb_build_array(jsonb_build_object('account', economy.account_of(p_member), 'delta', amount),
                      jsonb_build_object('account', economy.system_account('treasury'), 'delta', -amount)));
  insert into economy.reward_claims(member_id, kind, day, streak, amount) values (p_member, 'daily', today, streak, amount);
  return json_build_object('success', true, 'amount', amount, 'streak', streak, 'bonus_item', streak % 3 = 0,
    'balance', (select balance from economy.accounts where member_id = p_member));
end
$$;

create or replace function public.svc_claim_weekly(p_member uuid) returns json
language plpgsql security definer set search_path = '' as
$$
declare today date := economy.today(); monday date := date_trunc('week', economy.today())::date; st json; amount bigint;
begin
  if not economy.is_member(p_member) then return core.json_error('NOT_A_MEMBER'); end if;
  st := economy.reward_status(p_member);
  if not (st->>'weekly_available')::boolean then return core.json_error('NOT_AVAILABLE'); end if;
  amount := (st->>'weekly_reward')::bigint;
  perform economy.post('weekly:' || p_member || ':' || monday, 'weekly', monday::text, null, null,
    jsonb_build_array(jsonb_build_object('account', economy.account_of(p_member), 'delta', amount),
                      jsonb_build_object('account', economy.system_account('treasury'), 'delta', -amount)));
  insert into economy.reward_claims(member_id, kind, day, streak, amount) values (p_member, 'weekly', monday, 1, amount);
  return json_build_object('success', true, 'amount', amount, 'balance', (select balance from economy.accounts where member_id = p_member));
end
$$;

create or replace function public.svc_pp_balance(p_member uuid) returns json
language sql stable security definer set search_path = '' as
$$ select json_build_object('success', true, 'balance', coalesce((select balance from economy.accounts where member_id = p_member), 0), 'rewards', economy.reward_status(p_member)) $$;

revoke all on function public.app_pp_summary(), public.app_pp_send(text, bigint, text), public.staff_pp_adjust(uuid, bigint, text),
  public.svc_claim_daily(uuid), public.svc_claim_weekly(uuid), public.svc_pp_balance(uuid) from public, anon, authenticated, service_role;
grant execute on function public.app_pp_summary(), public.app_pp_send(text, bigint, text), public.staff_pp_adjust(uuid, bigint, text) to authenticated;
grant execute on function public.svc_claim_daily(uuid), public.svc_claim_weekly(uuid), public.svc_pp_balance(uuid) to service_role;
