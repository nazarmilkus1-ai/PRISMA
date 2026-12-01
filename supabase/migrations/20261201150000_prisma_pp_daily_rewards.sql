-- PRISMA Points: daily and weekly rewards. Small by design so they do not devalue PP:
--   daily  : 3 PP on day 1, +1 per streak day, capped at 8 PP; every 3rd streak day adds a small food item
--   weekly : needs 4 daily claims in the same week; 25 PP + 4 bottles o' enchanting
-- Days and weeks are counted in Kyiv time. Idempotent through (kind, ref) in the PP ledger.

create table if not exists public.pp_daily_state (
  user_id uuid primary key references public.users(id) on delete cascade,
  last_day date,
  streak integer not null default 0,
  week_start date,
  week_days integer not null default 0,
  weekly_claimed_week date,
  updated_at timestamptz not null default now()
);
alter table public.pp_daily_state enable row level security;
revoke all on public.pp_daily_state from public, anon, authenticated;
grant select, insert, update on public.pp_daily_state to service_role;

create or replace function private.pp_today() returns date
language sql stable set search_path='' as $$ select (now() at time zone 'Europe/Kyiv')::date $$;
revoke all on function private.pp_today() from public, anon, authenticated;

create or replace function public.mc_daily_status(p_user_id uuid)
returns json
language plpgsql security definer set search_path=''
as $function$
declare
  s public.pp_daily_state%rowtype;
  today date := private.pp_today();
  wk date := date_trunc('week', private.pp_today())::date;
  next_streak integer;
  days integer;
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  select * into s from public.pp_daily_state where user_id = p_user_id;
  if not found then s.streak := 0; s.week_days := 0; end if;
  next_streak := case when s.last_day = today - 1 then s.streak + 1 when s.last_day = today then s.streak else 1 end;
  days := case when s.week_start = wk then s.week_days else 0 end;
  return json_build_object('success', true,
    'balance', coalesce((select balance from public.pp_accounts where user_id = p_user_id), 0),
    'streak', case when s.last_day in (today, today - 1) then s.streak else 0 end,
    'daily_available', coalesce(s.last_day, date '1970-01-01') < today,
    'daily_reward', least(2 + next_streak, 8),
    'daily_item', next_streak % 3 = 0,
    'week_days', days,
    'weekly_needed', 4,
    'weekly_available', days >= 4 and coalesce(s.weekly_claimed_week, date '1970-01-01') < wk,
    'weekly_reward', 25);
end;
$function$;

create or replace function public.mc_daily_claim(p_user_id uuid, p_kind text)
returns json
language plpgsql security definer set search_path=''
as $function$
declare
  s public.pp_daily_state%rowtype;
  today date := private.pp_today();
  wk date := date_trunc('week', private.pp_today())::date;
  reward integer;
  bal bigint;
  items json := '[]'::json;
begin
  if not private.pp_member(p_user_id) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  if p_kind not in ('daily', 'weekly') then return json_build_object('success', false, 'error', 'INVALID_KIND'); end if;
  insert into public.pp_daily_state(user_id) values (p_user_id) on conflict do nothing;
  select * into s from public.pp_daily_state where user_id = p_user_id for update;

  if p_kind = 'daily' then
    if s.last_day = today then return json_build_object('success', false, 'error', 'ALREADY_CLAIMED'); end if;
    s.streak := case when s.last_day = today - 1 then s.streak + 1 else 1 end;
    s.week_days := case when s.week_start = wk then s.week_days + 1 else 1 end;
    reward := least(2 + s.streak, 8);
    bal := private.pp_apply(p_user_id, reward, 'reward', 'daily:' || today, 'Ежедневная награда, серия ' || s.streak);
    if s.streak % 3 = 0 then items := json_build_array(json_build_object('material', 'COOKED_BEEF', 'amount', 8)); end if;
    update public.pp_daily_state
       set last_day = today, streak = s.streak, week_start = wk, week_days = s.week_days, updated_at = now()
     where user_id = p_user_id;
    return json_build_object('success', true, 'kind', 'daily', 'paid', reward, 'balance', bal, 'streak', s.streak,
      'week_days', s.week_days, 'items', items);
  end if;

  if s.weekly_claimed_week = wk then return json_build_object('success', false, 'error', 'ALREADY_CLAIMED'); end if;
  if s.week_start is distinct from wk or s.week_days < 4 then
    return json_build_object('success', false, 'error', 'NOT_ENOUGH_DAYS', 'week_days', case when s.week_start = wk then s.week_days else 0 end);
  end if;
  bal := private.pp_apply(p_user_id, 25, 'reward', 'weekly:' || wk, 'Недельная награда');
  update public.pp_daily_state set weekly_claimed_week = wk, updated_at = now() where user_id = p_user_id;
  return json_build_object('success', true, 'kind', 'weekly', 'paid', 25, 'balance', bal,
    'items', json_build_array(json_build_object('material', 'EXPERIENCE_BOTTLE', 'amount', 4)));
end;
$function$;

revoke all on function public.mc_daily_status(uuid) from public, anon, authenticated;
grant execute on function public.mc_daily_status(uuid) to service_role;
revoke all on function public.mc_daily_claim(uuid,text) from public, anon, authenticated;
grant execute on function public.mc_daily_claim(uuid,text) to service_role;
