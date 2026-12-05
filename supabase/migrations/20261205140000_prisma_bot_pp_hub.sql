-- One read-only call for the Telegram «PP» hub: balance, rewards, bank and exchange for a member identified by Telegram id.
create or replace function public.bot_pp_hub(p_tg_id bigint) returns json
language plpgsql security definer set search_path='' as $function$
declare uid uuid := private.get_user_by_tg_id(p_tg_id); d json; b json; m json;
begin
  if uid is null or not private.pp_member(uid) then return json_build_object('success', false, 'error', 'NOT_A_MEMBER'); end if;
  d := public.mc_daily_status(uid);
  b := private.bank_status(uid);
  m := private.market_status(uid);
  return json_build_object('success', true,
    'balance', coalesce((select balance from public.pp_accounts where user_id = uid), 0),
    'daily', json_build_object('available', (d->>'daily_available')::boolean, 'reward', d->'daily_reward', 'streak', d->'streak',
                               'week_days', d->'week_days', 'weekly_needed', d->'weekly_needed', 'weekly_available', (d->>'weekly_available')::boolean, 'weekly_reward', d->'weekly_reward'),
    'bank', json_build_object('open_total', b->'open_total', 'deposits', coalesce(json_array_length(b->'deposits'), 0),
                              'matured', coalesce((select count(*) from json_array_elements(b->'deposits') x where (x->>'matured')::boolean), 0)),
    'market', json_build_object('price', m->'price', 'change_pct', m->'change_pct', 'units', m->'units', 'value', m->'value'));
end;
$function$;
revoke all on function public.bot_pp_hub(bigint) from public, anon, authenticated;
grant execute on function public.bot_pp_hub(bigint) to service_role;
