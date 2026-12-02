-- PRISMA Bank: term deposits in PP, paid from a shared bank fund. Interest can never print PP:
--   * the fund is fed by 50% of shop spending, a 1% deposit fee and a 5% early-withdrawal penalty (+ a one-time 500 PP seed);
--   * at maturity the interest is limited to half of the current fund, so an empty fund pays less, never more;
--   * deposits are principal held for the owner; the ledger rows (bank_deposit / bank_withdraw) keep everything auditable.

create table if not exists public.pp_bank_pool (
  id boolean primary key default true check (id),
  balance bigint not null default 0 check (balance >= 0),
  updated_at timestamptz not null default now()
);
insert into public.pp_bank_pool(id, balance) values (true, 500) on conflict (id) do nothing;

create table if not exists public.pp_bank_deposits (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  principal bigint not null check (principal > 0),
  term_days integer not null check (term_days in (7, 30)),
  rate_pct numeric(5,2) not null,
  opened_at timestamptz not null default now(),
  matures_at timestamptz not null,
  status text not null default 'open' check (status in ('open', 'closed')),
  closed_at timestamptz,
  paid_out bigint
);
create index if not exists pp_bank_deposits_user_idx on public.pp_bank_deposits(user_id, status);

alter table public.pp_bank_pool enable row level security;
alter table public.pp_bank_deposits enable row level security;
revoke all on public.pp_bank_pool, public.pp_bank_deposits from public, anon, authenticated;
grant select, insert, update on public.pp_bank_pool, public.pp_bank_deposits to service_role;

alter table public.pp_purchases add column if not exists pool_share bigint not null default 0;

create or replace function private.bank_pool_add(p_amount bigint) returns void
language sql security definer set search_path='' as $$
  update public.pp_bank_pool set balance = balance + greatest(p_amount, 0), updated_at = now() where id;
$$;
revoke all on function private.bank_pool_add(bigint) from public, anon, authenticated;

-- Shop spending feeds the fund; a refund takes the share back (never below zero).
create or replace function public.mc_pp_buy(p_user_id uuid, p_sku text)
returns json
language plpgsql security definer set search_path=''
as $function$
declare
  item public.pp_shop_items%rowtype;
  purchase uuid;
  bal bigint;
  share bigint;
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  select * into item from public.pp_shop_items where sku = p_sku and active;
  if not found then return json_build_object('success', false, 'error', 'ITEM_NOT_FOUND'); end if;
  purchase := gen_random_uuid();
  begin
    bal := private.pp_apply(p_user_id, -item.price, 'shop', purchase::text, item.sku);
  exception when others then
    if sqlerrm = 'INSUFFICIENT_PP' then return json_build_object('success', false, 'error', 'INSUFFICIENT_PP'); end if;
    raise;
  end;
  share := item.price / 2;
  insert into public.pp_purchases(id, user_id, sku, price, pool_share) values (purchase, p_user_id, item.sku, item.price, share);
  perform private.bank_pool_add(share);
  return json_build_object('success', true, 'purchase_id', purchase, 'balance', bal, 'kind', item.kind,
    'payload', item.payload, 'title', item.title);
end;
$function$;

create or replace function public.mc_pp_refund(p_user_id uuid, p_purchase_id uuid)
returns json
language plpgsql security definer set search_path=''
as $function$
declare
  row public.pp_purchases%rowtype;
  bal bigint;
begin
  select * into row from public.pp_purchases where id = p_purchase_id and user_id = p_user_id for update;
  if not found then return json_build_object('success', false, 'error', 'NOT_FOUND'); end if;
  if row.status = 'refunded' then return json_build_object('success', true, 'already', true); end if;
  bal := private.pp_apply(p_user_id, row.price, 'refund', p_purchase_id::text, row.sku);
  update public.pp_purchases set status = 'refunded' where id = p_purchase_id;
  update public.pp_bank_pool set balance = balance - least(balance, row.pool_share), updated_at = now() where id;
  return json_build_object('success', true, 'balance', bal);
end;
$function$;

create or replace function private.bank_status(p_user uuid) returns json
language sql stable security definer set search_path='' as $$
  select json_build_object('success', true,
    'balance', coalesce((select balance from public.pp_accounts where user_id = p_user), 0),
    'pool', (select balance from public.pp_bank_pool where id),
    'plans', json_build_array(json_build_object('days', 7, 'rate', 3), json_build_object('days', 30, 'rate', 15)),
    'min_deposit', 10, 'max_total', 5000, 'fee_pct', 1, 'penalty_pct', 5,
    'open_total', coalesce((select sum(principal) from public.pp_bank_deposits where user_id = p_user and status = 'open'), 0),
    'deposits', coalesce((select json_agg(json_build_object('id', d.id, 'principal', d.principal, 'days', d.term_days,
        'rate', d.rate_pct, 'interest', floor(d.principal * d.rate_pct / 100), 'opened_at', d.opened_at,
        'matures_at', d.matures_at, 'matured', d.matures_at <= now()) order by d.matures_at)
      from public.pp_bank_deposits d where d.user_id = p_user and d.status = 'open'), '[]'::json));
$$;
revoke all on function private.bank_status(uuid) from public, anon, authenticated;

create or replace function private.bank_open(p_user uuid, p_amount bigint, p_days integer) returns json
language plpgsql security definer set search_path='' as $function$
declare
  rate numeric;
  fee bigint;
  net_amount bigint;
  dep uuid := gen_random_uuid();
  bal bigint;
  open_total bigint;
begin
  rate := case p_days when 7 then 3 when 30 then 15 else null end;
  if rate is null then return json_build_object('success', false, 'error', 'INVALID_TERM'); end if;
  if p_amount is null or p_amount < 10 then return json_build_object('success', false, 'error', 'AMOUNT_TOO_SMALL'); end if;
  perform 1 from public.pp_accounts where user_id = p_user for update;
  select coalesce(sum(principal), 0) into open_total from public.pp_bank_deposits where user_id = p_user and status = 'open';
  if open_total + p_amount > 5000 then return json_build_object('success', false, 'error', 'LIMIT_REACHED'); end if;
  begin
    bal := private.pp_apply(p_user, -p_amount, 'bank_deposit', dep::text, p_days || ' дн.');
  exception when others then
    if sqlerrm = 'INSUFFICIENT_PP' then return json_build_object('success', false, 'error', 'INSUFFICIENT_PP'); end if;
    raise;
  end;
  fee := p_amount / 100;
  net_amount := p_amount - fee;
  insert into public.pp_bank_deposits(id, user_id, principal, term_days, rate_pct, matures_at)
    values (dep, p_user, net_amount, p_days, rate, now() + make_interval(days => p_days));
  perform private.bank_pool_add(fee);
  return json_build_object('success', true, 'deposit_id', dep, 'balance', bal, 'principal', net_amount, 'fee', fee);
end;
$function$;
revoke all on function private.bank_open(uuid,bigint,integer) from public, anon, authenticated;

create or replace function private.bank_close(p_user uuid, p_deposit uuid) returns json
language plpgsql security definer set search_path='' as $function$
declare
  d public.pp_bank_deposits%rowtype;
  interest bigint := 0;
  penalty bigint := 0;
  payout bigint;
  available bigint;
  bal bigint;
begin
  select * into d from public.pp_bank_deposits where id = p_deposit and user_id = p_user for update;
  if not found or d.status <> 'open' then return json_build_object('success', false, 'error', 'NOT_FOUND'); end if;
  if d.matures_at <= now() then
    select balance into available from public.pp_bank_pool where id for update;
    interest := least(floor(d.principal * d.rate_pct / 100)::bigint, available / 2);
    update public.pp_bank_pool set balance = balance - interest, updated_at = now() where id;
  else
    penalty := d.principal * 5 / 100;
    perform private.bank_pool_add(penalty);
  end if;
  payout := d.principal + interest - penalty;
  bal := private.pp_apply(p_user, payout, 'bank_withdraw', d.id::text, case when interest > 0 then 'вклад + проценты' else 'вклад' end);
  update public.pp_bank_deposits set status = 'closed', closed_at = now(), paid_out = payout where id = d.id;
  return json_build_object('success', true, 'payout', payout, 'interest', interest, 'penalty', penalty, 'balance', bal,
    'early', d.matures_at > now());
end;
$function$;
revoke all on function private.bank_close(uuid,uuid) from public, anon, authenticated;

-- Plugin (service role) wrappers.
create or replace function public.mc_bank_status(p_user_id uuid) returns json
language plpgsql security definer set search_path='' as $$
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  return private.bank_status(p_user_id);
end; $$;
create or replace function public.mc_bank_open(p_user_id uuid, p_amount bigint, p_days integer) returns json
language plpgsql security definer set search_path='' as $$
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  return private.bank_open(p_user_id, p_amount, p_days);
end; $$;
create or replace function public.mc_bank_close(p_user_id uuid, p_deposit_id uuid) returns json
language plpgsql security definer set search_path='' as $$
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  return private.bank_close(p_user_id, p_deposit_id);
end; $$;

-- Site (signed-in participant) wrappers: the caller is resolved from auth.uid().
create or replace function private.bank_caller() returns uuid
language sql stable security definer set search_path='' as $$
  select u.id from public.users u where u.auth_user_id = (select auth.uid()) and u.deleted_at is null and u.status::text = 'ACCEPTED';
$$;
revoke all on function private.bank_caller() from public, anon, authenticated;

create or replace function public.participant_bank_status() returns json
language plpgsql security definer set search_path='' as $$
declare me uuid := private.bank_caller();
begin
  if me is null then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  return private.bank_status(me);
end; $$;
create or replace function public.participant_bank_open(p_amount bigint, p_days integer) returns json
language plpgsql security definer set search_path='' as $$
declare me uuid := private.bank_caller();
begin
  if me is null then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  return private.bank_open(me, p_amount, p_days);
end; $$;
create or replace function public.participant_bank_close(p_deposit_id uuid) returns json
language plpgsql security definer set search_path='' as $$
declare me uuid := private.bank_caller();
begin
  if me is null then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  return private.bank_close(me, p_deposit_id);
end; $$;

revoke all on function public.mc_bank_status(uuid) from public, anon, authenticated;
grant execute on function public.mc_bank_status(uuid) to service_role;
revoke all on function public.mc_bank_open(uuid,bigint,integer) from public, anon, authenticated;
grant execute on function public.mc_bank_open(uuid,bigint,integer) to service_role;
revoke all on function public.mc_bank_close(uuid,uuid) from public, anon, authenticated;
grant execute on function public.mc_bank_close(uuid,uuid) to service_role;
revoke all on function public.participant_bank_status() from public, anon;
grant execute on function public.participant_bank_status() to authenticated;
revoke all on function public.participant_bank_open(bigint,integer) from public, anon;
grant execute on function public.participant_bank_open(bigint,integer) to authenticated;
revoke all on function public.participant_bank_close(uuid) from public, anon;
grant execute on function public.participant_bank_close(uuid) to authenticated;
revoke all on function public.mc_pp_buy(uuid,text) from public, anon, authenticated;
grant execute on function public.mc_pp_buy(uuid,text) to service_role;
revoke all on function public.mc_pp_refund(uuid,uuid) from public, anon, authenticated;
grant execute on function public.mc_pp_refund(uuid,uuid) to service_role;
