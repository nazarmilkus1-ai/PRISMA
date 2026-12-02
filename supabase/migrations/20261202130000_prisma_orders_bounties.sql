-- PRISMA order board and opt-in bounties (PP economy, stage 4).
-- Orders: a player escrows PP and asks for N items; another player delivers them and gets the price minus 5% (the fee goes to the bank fund).
-- Bounties: PvP is never forced. A player must opt in first; only then can others place a bounty on them. 10% of a claimed bounty goes to the fund.

create table if not exists public.pp_orders (
  id uuid primary key default gen_random_uuid(),
  poster_id uuid not null references public.users(id) on delete cascade,
  material text not null check (material ~ '^[A-Z0-9_]{3,64}$'),
  qty integer not null check (qty between 1 and 2304),
  price bigint not null check (price between 1 and 5000),
  status text not null default 'open' check (status in ('open', 'filled', 'collected', 'cancelled', 'expired')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '7 days',
  filled_by uuid references public.users(id) on delete set null,
  filled_at timestamptz
);
create index if not exists pp_orders_open_idx on public.pp_orders(status, created_at desc);
create index if not exists pp_orders_poster_idx on public.pp_orders(poster_id, status);

create table if not exists public.pp_bounty_optin (
  user_id uuid primary key references public.users(id) on delete cascade,
  enabled boolean not null default false,
  updated_at timestamptz not null default now()
);
create table if not exists public.pp_bounties (
  id uuid primary key default gen_random_uuid(),
  target_id uuid not null references public.users(id) on delete cascade,
  placer_id uuid not null references public.users(id) on delete cascade,
  amount bigint not null check (amount between 50 and 5000),
  status text not null default 'active' check (status in ('active', 'claimed', 'cancelled', 'expired')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '7 days',
  claimed_by uuid references public.users(id) on delete set null,
  claimed_at timestamptz
);
create index if not exists pp_bounties_target_idx on public.pp_bounties(target_id, status);

alter table public.pp_orders enable row level security;
alter table public.pp_bounty_optin enable row level security;
alter table public.pp_bounties enable row level security;
revoke all on public.pp_orders, public.pp_bounty_optin, public.pp_bounties from public, anon, authenticated;
grant select, insert, update on public.pp_orders, public.pp_bounty_optin, public.pp_bounties to service_role;

create or replace function private.economy_expire() returns void
language plpgsql security definer set search_path='' as $function$
declare r record;
begin
  for r in select id, poster_id, price from public.pp_orders where status = 'open' and expires_at <= now() for update skip locked loop
    perform private.pp_apply(r.poster_id, r.price, 'order_refund', r.id::text, 'заказ истёк');
    update public.pp_orders set status = 'expired' where id = r.id;
  end loop;
  for r in select id, placer_id, amount from public.pp_bounties where status = 'active' and expires_at <= now() for update skip locked loop
    perform private.pp_apply(r.placer_id, r.amount, 'bounty_refund', r.id::text, 'награда истекла');
    update public.pp_bounties set status = 'expired' where id = r.id;
  end loop;
end;
$function$;
revoke all on function private.economy_expire() from public, anon, authenticated;

create or replace function public.mc_order_create(p_user_id uuid, p_material text, p_qty integer, p_price bigint)
returns json language plpgsql security definer set search_path='' as $function$
declare oid uuid := gen_random_uuid(); bal bigint; mat text := upper(btrim(p_material));
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  if mat !~ '^[A-Z0-9_]{3,64}$' or p_qty is null or p_qty < 1 or p_qty > 2304 or p_price is null or p_price < 1 or p_price > 5000 then
    return json_build_object('success', false, 'error', 'INVALID_ORDER');
  end if;
  if (select count(*) from public.pp_orders where poster_id = p_user_id and status in ('open', 'filled')) >= 5 then
    return json_build_object('success', false, 'error', 'TOO_MANY_ORDERS');
  end if;
  begin
    bal := private.pp_apply(p_user_id, -p_price, 'order_escrow', oid::text, mat || ' x' || p_qty);
  exception when others then
    if sqlerrm = 'INSUFFICIENT_PP' then return json_build_object('success', false, 'error', 'INSUFFICIENT_PP'); end if;
    raise;
  end;
  insert into public.pp_orders(id, poster_id, material, qty, price) values (oid, p_user_id, mat, p_qty, p_price);
  return json_build_object('success', true, 'order_id', oid, 'balance', bal);
end;
$function$;

create or replace function public.mc_order_list(p_user_id uuid)
returns json language plpgsql security definer set search_path='' as $function$
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  perform private.economy_expire();
  return json_build_object('success', true,
    'balance', coalesce((select balance from public.pp_accounts where user_id = p_user_id), 0),
    'others', coalesce((select json_agg(x) from (
        select o.id, o.material, o.qty, o.price, coalesce(u.minecraft_nickname, '?') as poster
        from public.pp_orders o join public.users u on u.id = o.poster_id
        where o.status = 'open' and o.poster_id <> p_user_id order by o.created_at desc limit 14) x), '[]'::json),
    'mine', coalesce((select json_agg(x) from (
        select o.id, o.material, o.qty, o.price, o.status from public.pp_orders o
        where o.poster_id = p_user_id and o.status in ('open', 'filled') order by o.created_at desc limit 5) x), '[]'::json));
end;
$function$;

create or replace function public.mc_order_fulfill(p_user_id uuid, p_order_id uuid)
returns json language plpgsql security definer set search_path='' as $function$
declare o public.pp_orders%rowtype; fee bigint; pay bigint; bal bigint;
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  select * into o from public.pp_orders where id = p_order_id for update;
  if not found or o.status <> 'open' or o.expires_at <= now() then return json_build_object('success', false, 'error', 'ORDER_GONE'); end if;
  if o.poster_id = p_user_id then return json_build_object('success', false, 'error', 'OWN_ORDER'); end if;
  fee := o.price * 5 / 100;
  pay := o.price - fee;
  bal := private.pp_apply(p_user_id, pay, 'order_pay', o.id::text, o.material || ' x' || o.qty);
  perform private.bank_pool_add(fee);
  update public.pp_orders set status = 'filled', filled_by = p_user_id, filled_at = now() where id = o.id;
  return json_build_object('success', true, 'paid', pay, 'balance', bal, 'material', o.material, 'qty', o.qty);
end;
$function$;

create or replace function public.mc_order_collect(p_user_id uuid, p_order_id uuid)
returns json language plpgsql security definer set search_path='' as $function$
declare o public.pp_orders%rowtype;
begin
  select * into o from public.pp_orders where id = p_order_id and poster_id = p_user_id for update;
  if not found or o.status <> 'filled' then return json_build_object('success', false, 'error', 'ORDER_GONE'); end if;
  update public.pp_orders set status = 'collected' where id = o.id;
  return json_build_object('success', true, 'material', o.material, 'qty', o.qty);
end;
$function$;

create or replace function public.mc_order_cancel(p_user_id uuid, p_order_id uuid)
returns json language plpgsql security definer set search_path='' as $function$
declare o public.pp_orders%rowtype; bal bigint;
begin
  select * into o from public.pp_orders where id = p_order_id and poster_id = p_user_id for update;
  if not found or o.status <> 'open' then return json_build_object('success', false, 'error', 'ORDER_GONE'); end if;
  bal := private.pp_apply(p_user_id, o.price, 'order_refund', o.id::text, 'заказ отменён');
  update public.pp_orders set status = 'cancelled' where id = o.id;
  return json_build_object('success', true, 'balance', bal);
end;
$function$;

create or replace function public.mc_bounty_optin(p_user_id uuid, p_enabled boolean)
returns json language plpgsql security definer set search_path='' as $function$
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  perform private.economy_expire();
  if not p_enabled and exists (select 1 from public.pp_bounties where target_id = p_user_id and status = 'active') then
    return json_build_object('success', false, 'error', 'HAS_BOUNTIES');
  end if;
  insert into public.pp_bounty_optin(user_id, enabled) values (p_user_id, p_enabled)
    on conflict (user_id) do update set enabled = excluded.enabled, updated_at = now();
  return json_build_object('success', true, 'enabled', p_enabled);
end;
$function$;

create or replace function public.mc_bounty_place(p_user_id uuid, p_target text, p_amount bigint)
returns json language plpgsql security definer set search_path='' as $function$
declare tid uuid; bid uuid := gen_random_uuid(); bal bigint;
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  if p_amount is null or p_amount < 50 or p_amount > 5000 then return json_build_object('success', false, 'error', 'INVALID_AMOUNT'); end if;
  tid := private.pp_resolve_target(p_target);
  if tid is null or not private.pp_member(tid) then return json_build_object('success', false, 'error', 'TARGET_NOT_FOUND'); end if;
  if tid = p_user_id then return json_build_object('success', false, 'error', 'SELF_TARGET'); end if;
  if not coalesce((select enabled from public.pp_bounty_optin where user_id = tid), false) then
    return json_build_object('success', false, 'error', 'TARGET_NOT_OPTED_IN');
  end if;
  if (select count(*) from public.pp_bounties where placer_id = p_user_id and status = 'active') >= 3 then
    return json_build_object('success', false, 'error', 'TOO_MANY_BOUNTIES');
  end if;
  begin
    bal := private.pp_apply(p_user_id, -p_amount, 'bounty_escrow', bid::text, 'награда за голову');
  exception when others then
    if sqlerrm = 'INSUFFICIENT_PP' then return json_build_object('success', false, 'error', 'INSUFFICIENT_PP'); end if;
    raise;
  end;
  insert into public.pp_bounties(id, target_id, placer_id, amount) values (bid, tid, p_user_id, p_amount);
  return json_build_object('success', true, 'balance', bal);
end;
$function$;

create or replace function public.mc_bounty_list(p_user_id uuid)
returns json language plpgsql security definer set search_path='' as $function$
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  perform private.economy_expire();
  return json_build_object('success', true,
    'opted_in', coalesce((select enabled from public.pp_bounty_optin where user_id = p_user_id), false),
    'balance', coalesce((select balance from public.pp_accounts where user_id = p_user_id), 0),
    'targets', coalesce((select json_agg(x) from (
        select u.minecraft_nickname as nickname, sum(b.amount) as total, count(*) as n
        from public.pp_bounties b join public.users u on u.id = b.target_id
        where b.status = 'active' group by u.minecraft_nickname order by sum(b.amount) desc limit 14) x), '[]'::json),
    'mine', coalesce((select json_agg(x) from (
        select b.id, u.minecraft_nickname as nickname, b.amount from public.pp_bounties b join public.users u on u.id = b.target_id
        where b.placer_id = p_user_id and b.status = 'active' order by b.created_at desc limit 3) x), '[]'::json));
end;
$function$;

create or replace function public.mc_bounty_cancel(p_user_id uuid, p_bounty_id uuid)
returns json language plpgsql security definer set search_path='' as $function$
declare b public.pp_bounties%rowtype; fee bigint; bal bigint;
begin
  select * into b from public.pp_bounties where id = p_bounty_id and placer_id = p_user_id for update;
  if not found or b.status <> 'active' then return json_build_object('success', false, 'error', 'NOT_FOUND'); end if;
  fee := b.amount / 5;
  bal := private.pp_apply(p_user_id, b.amount - fee, 'bounty_refund', b.id::text, 'награда отозвана');
  perform private.bank_pool_add(fee);
  update public.pp_bounties set status = 'cancelled' where id = b.id;
  return json_build_object('success', true, 'balance', bal, 'fee', fee);
end;
$function$;

-- Called by the plugin when a player kills another player. Pays only if the victim opted in and has active bounties.
create or replace function public.mc_bounty_claim(p_killer_id uuid, p_victim_id uuid)
returns json language plpgsql security definer set search_path='' as $function$
declare total bigint := 0; n integer := 0; fee bigint; pay bigint; bal bigint; r record;
begin
  if p_killer_id = p_victim_id or not private.pp_member(p_killer_id) or not private.pp_member(p_victim_id) then
    return json_build_object('success', true, 'paid', 0);
  end if;
  if not coalesce((select enabled from public.pp_bounty_optin where user_id = p_victim_id), false) then
    return json_build_object('success', true, 'paid', 0);
  end if;
  perform private.economy_expire();
  if exists (select 1 from public.pp_bounties where target_id = p_victim_id and claimed_by = p_killer_id
             and status = 'claimed' and claimed_at > now() - interval '6 hours') then
    return json_build_object('success', true, 'paid', 0, 'cooldown', true);
  end if;
  for r in select id, amount from public.pp_bounties
           where target_id = p_victim_id and status = 'active' and placer_id <> p_killer_id for update loop
    total := total + r.amount; n := n + 1;
    update public.pp_bounties set status = 'claimed', claimed_by = p_killer_id, claimed_at = now() where id = r.id;
  end loop;
  if total = 0 then return json_build_object('success', true, 'paid', 0); end if;
  fee := total / 10;
  pay := total - fee;
  bal := private.pp_apply(p_killer_id, pay, 'bounty_paid', 'k:' || p_killer_id || ':' || p_victim_id || ':' || extract(epoch from now())::bigint, 'награда за голову');
  perform private.bank_pool_add(fee);
  return json_build_object('success', true, 'paid', pay, 'count', n, 'balance', bal);
end;
$function$;

revoke all on function public.mc_order_create(uuid,text,integer,bigint) from public, anon, authenticated;
grant execute on function public.mc_order_create(uuid,text,integer,bigint) to service_role;
revoke all on function public.mc_order_list(uuid) from public, anon, authenticated;
grant execute on function public.mc_order_list(uuid) to service_role;
revoke all on function public.mc_order_fulfill(uuid,uuid) from public, anon, authenticated;
grant execute on function public.mc_order_fulfill(uuid,uuid) to service_role;
revoke all on function public.mc_order_collect(uuid,uuid) from public, anon, authenticated;
grant execute on function public.mc_order_collect(uuid,uuid) to service_role;
revoke all on function public.mc_order_cancel(uuid,uuid) from public, anon, authenticated;
grant execute on function public.mc_order_cancel(uuid,uuid) to service_role;
revoke all on function public.mc_bounty_optin(uuid,boolean) from public, anon, authenticated;
grant execute on function public.mc_bounty_optin(uuid,boolean) to service_role;
revoke all on function public.mc_bounty_place(uuid,text,bigint) from public, anon, authenticated;
grant execute on function public.mc_bounty_place(uuid,text,bigint) to service_role;
revoke all on function public.mc_bounty_list(uuid) from public, anon, authenticated;
grant execute on function public.mc_bounty_list(uuid) to service_role;
revoke all on function public.mc_bounty_cancel(uuid,uuid) from public, anon, authenticated;
grant execute on function public.mc_bounty_cancel(uuid,uuid) to service_role;
revoke all on function public.mc_bounty_claim(uuid,uuid) from public, anon, authenticated;
grant execute on function public.mc_bounty_claim(uuid,uuid) to service_role;
