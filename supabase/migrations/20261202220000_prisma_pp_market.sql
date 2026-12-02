-- PRISMA Exchange: a synthetic "PRISMA Index" priced in PP, traded against the bank fund.
-- The price follows a mean-reverting random walk advanced lazily in 5-minute ticks on the server (nobody can predict it:
-- the salt never leaves the database). The bank fund is the counterparty, so PP are conserved: a player's loss becomes the
-- fund's gain and the other way round. Exposure is capped by the fund, sells are never paid more than the fund holds,
-- and every trade pays a 2% fee into the fund. Base price 10 PP, hard bounds 2..50.

create table if not exists public.market_state (
  id boolean primary key default true check (id),
  price numeric(12,4) not null default 10,
  last_tick timestamptz not null default now(),
  salt text not null default md5(random()::text || clock_timestamp()::text)
);
insert into public.market_state(id) values (true) on conflict (id) do nothing;
create table if not exists public.market_ticks (
  ts timestamptz primary key,
  price numeric(12,4) not null
);
insert into public.market_ticks(ts, price) select last_tick, price from public.market_state on conflict do nothing;
create table if not exists public.market_positions (
  user_id uuid primary key references public.users(id) on delete cascade,
  units integer not null default 0 check (units >= 0),
  spent bigint not null default 0 check (spent >= 0),
  trades_day date,
  trades_today integer not null default 0
);
alter table public.market_state enable row level security;
alter table public.market_ticks enable row level security;
alter table public.market_positions enable row level security;
revoke all on public.market_state, public.market_ticks, public.market_positions from public, anon, authenticated;
grant select, insert, update, delete on public.market_state, public.market_ticks, public.market_positions to service_role;

create or replace function private.market_advance() returns numeric
language plpgsql security definer set search_path='' as $function$
declare s public.market_state%rowtype; steps integer; i integer; bucket bigint; u1 numeric; u2 numeric; p numeric; t timestamptz;
begin
  select * into s from public.market_state where id for update;
  steps := least(floor(extract(epoch from (now() - s.last_tick)) / 300)::integer, 288);
  p := s.price; t := s.last_tick;
  for i in 1..steps loop
    t := t + interval '5 minutes';
    bucket := floor(extract(epoch from t) / 300)::bigint;
    u1 := (('x' || substr(md5(s.salt || ':' || bucket || ':a'), 1, 8))::bit(32)::bigint)::numeric / 4294967296 - 0.5;
    u2 := (('x' || substr(md5(s.salt || ':' || bucket || ':b'), 1, 8))::bit(32)::bigint)::numeric / 4294967296 - 0.5;
    p := greatest(2, least(50, p * (1 + 0.014 * (u1 + u2) + 0.03 * (10 - p) / 10)));
    insert into public.market_ticks(ts, price) values (t, round(p, 4)) on conflict do nothing;
  end loop;
  if steps > 0 then
    update public.market_state set price = round(p, 4), last_tick = t where id;
    delete from public.market_ticks where ts < now() - interval '14 days';
  end if;
  return round(p, 4);
end;
$function$;
revoke all on function private.market_advance() from public, anon, authenticated;

create or replace function private.market_status(p_user uuid) returns json
language plpgsql security definer set search_path='' as $function$
declare p numeric; pos public.market_positions%rowtype; ref numeric; hi numeric; lo numeric;
begin
  p := private.market_advance();
  select * into pos from public.market_positions where user_id = p_user;
  if not found then pos.units := 0; pos.spent := 0; end if;
  select price into ref from public.market_ticks where ts <= now() - interval '24 hours' order by ts desc limit 1;
  if ref is null then select price into ref from public.market_ticks order by ts asc limit 1; end if;
  select max(price), min(price) into hi, lo from public.market_ticks where ts >= now() - interval '24 hours';
  return json_build_object('success', true, 'price', p, 'change_pct', round((p - ref) / ref * 100, 2),
    'high', coalesce(hi, p), 'low', coalesce(lo, p), 'fee_pct', 2, 'max_units', 500, 'max_trade', 100,
    'balance', coalesce((select balance from public.pp_accounts where user_id = p_user), 0),
    'pool', (select balance from public.pp_bank_pool where id),
    'units', pos.units, 'spent', pos.spent, 'value', floor(p * pos.units),
    'history', coalesce((select json_agg(json_build_array(extract(epoch from ts)::bigint, price) order by ts)
                         from (select ts, price from public.market_ticks where ts >= now() - interval '24 hours' order by ts desc limit 288) h), '[]'::json));
end;
$function$;
revoke all on function private.market_status(uuid) from public, anon, authenticated;

create or replace function private.market_trade(p_user uuid, p_side text, p_units integer) returns json
language plpgsql security definer set search_path='' as $function$
declare p numeric; pos public.market_positions%rowtype; cost bigint; fee bigint; total bigint; gross bigint; payout bigint;
        avail bigint; bal bigint; exposure numeric; spent_cut bigint;
begin
  if p_units is null or p_units < 1 or p_units > 100 then return json_build_object('success', false, 'error', 'INVALID_UNITS'); end if;
  if p_side not in ('buy', 'sell') then return json_build_object('success', false, 'error', 'INVALID_SIDE'); end if;
  p := private.market_advance();
  insert into public.market_positions(user_id) values (p_user) on conflict do nothing;
  select * into pos from public.market_positions where user_id = p_user for update;
  if pos.trades_day is distinct from private.pp_today() then pos.trades_day := private.pp_today(); pos.trades_today := 0; end if;
  if pos.trades_today >= 30 then return json_build_object('success', false, 'error', 'DAILY_LIMIT'); end if;

  if p_side = 'buy' then
    if pos.units + p_units > 500 then return json_build_object('success', false, 'error', 'POSITION_LIMIT'); end if;
    cost := ceil(p * p_units)::bigint;
    fee := ceil(cost * 0.02)::bigint;
    total := cost + fee;
    select balance into avail from public.pp_bank_pool where id for update;
    select coalesce(sum(units), 0) * p into exposure from public.market_positions;
    if exposure + p * p_units > (avail + total) * 0.5 then return json_build_object('success', false, 'error', 'MARKET_FULL'); end if;
    begin
      bal := private.pp_apply(p_user, -total, 'market_buy', p_user::text || ':' || extract(epoch from clock_timestamp()), p_units || ' ед. по ' || p);
    exception when others then
      if sqlerrm = 'INSUFFICIENT_PP' then return json_build_object('success', false, 'error', 'INSUFFICIENT_PP'); end if;
      raise;
    end;
    perform private.bank_pool_add(total);
    update public.market_positions set units = pos.units + p_units, spent = pos.spent + total,
      trades_day = pos.trades_day, trades_today = pos.trades_today + 1 where user_id = p_user;
    return json_build_object('success', true, 'side', 'buy', 'units', p_units, 'price', p, 'paid', total, 'balance', bal);
  end if;

  if pos.units < p_units then return json_build_object('success', false, 'error', 'NOT_ENOUGH_UNITS'); end if;
  gross := floor(p * p_units)::bigint;
  fee := ceil(gross * 0.02)::bigint;
  payout := greatest(gross - fee, 0);
  select balance into avail from public.pp_bank_pool where id for update;
  payout := least(payout, avail);
  update public.pp_bank_pool set balance = balance - payout, updated_at = now() where id;
  bal := private.pp_apply(p_user, payout, 'market_sell', p_user::text || ':' || extract(epoch from clock_timestamp()), p_units || ' ед. по ' || p);
  spent_cut := floor(pos.spent::numeric * p_units / pos.units)::bigint;
  update public.market_positions set units = pos.units - p_units, spent = greatest(pos.spent - spent_cut, 0),
    trades_day = pos.trades_day, trades_today = pos.trades_today + 1 where user_id = p_user;
  return json_build_object('success', true, 'side', 'sell', 'units', p_units, 'price', p, 'received', payout, 'balance', bal,
    'pnl', payout - spent_cut);
end;
$function$;
revoke all on function private.market_trade(uuid,text,integer) from public, anon, authenticated;

create or replace function public.mc_market_status(p_user_id uuid) returns json
language plpgsql security definer set search_path='' as $function$
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  return private.market_status(p_user_id);
end;
$function$;
create or replace function public.mc_market_trade(p_user_id uuid, p_side text, p_units integer) returns json
language plpgsql security definer set search_path='' as $function$
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  return private.market_trade(p_user_id, p_side, p_units);
end;
$function$;
create or replace function public.participant_market_status() returns json
language plpgsql security definer set search_path='' as $function$
declare me uuid := private.bank_caller();
begin
  if me is null then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  return private.market_status(me);
end;
$function$;
create or replace function public.participant_market_trade(p_side text, p_units integer) returns json
language plpgsql security definer set search_path='' as $function$
declare me uuid := private.bank_caller();
begin
  if me is null then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  return private.market_trade(me, p_side, p_units);
end;
$function$;
revoke all on function public.mc_market_status(uuid) from public, anon, authenticated;
grant execute on function public.mc_market_status(uuid) to service_role;
revoke all on function public.mc_market_trade(uuid,text,integer) from public, anon, authenticated;
grant execute on function public.mc_market_trade(uuid,text,integer) to service_role;
revoke all on function public.participant_market_status() from public, anon;
grant execute on function public.participant_market_status() to authenticated;
revoke all on function public.participant_market_trade(text,integer) from public, anon;
grant execute on function public.participant_market_trade(text,integer) to authenticated;
