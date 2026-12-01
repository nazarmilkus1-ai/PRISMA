-- PRISMA Points for the participant cabinet: own balance and last ledger rows.
-- The caller is resolved from auth.uid(); a client cannot read another user's account.
create or replace function public.participant_get_pp()
returns jsonb
language sql
stable
security definer
set search_path to ''
as $function$
  with me as (
    select u.id from public.users u where u.auth_user_id = (select auth.uid()) and u.deleted_at is null
  )
  select case when not exists (select 1 from me) then null else jsonb_build_object(
    'balance', coalesce((select a.balance from public.pp_accounts a join me on me.id = a.user_id), 0),
    'history', coalesce((
      select jsonb_agg(jsonb_build_object('delta', l.delta, 'balance_after', l.balance_after, 'kind', l.kind,
                                          'note', left(coalesce(l.note, ''), 120), 'created_at', l.created_at) order by l.id desc)
      from (select * from public.pp_ledger p where p.user_id = (select id from me) order by p.id desc limit 10) l
    ), '[]'::jsonb)
  ) end;
$function$;

revoke all on function public.participant_get_pp() from public, anon;
grant execute on function public.participant_get_pp() to authenticated;
