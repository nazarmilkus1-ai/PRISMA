\set ON_ERROR_STOP on
-- members: two accepted members and one applicant
insert into core.members(id, display_name, status, joined_at) values
  ('00000000-0000-0000-0000-0000000000c1', 'Ann', 'member', now()),
  ('00000000-0000-0000-0000-0000000000c2', 'Ben', 'member', now()),
  ('00000000-0000-0000-0000-0000000000c3', 'Newbie', 'applicant', null);
insert into core.identities(member_id, kind, external_id) values
  ('00000000-0000-0000-0000-0000000000c1', 'web', '00000000-0000-0000-0000-0000000000d1'),
  ('00000000-0000-0000-0000-0000000000c2', 'web', '00000000-0000-0000-0000-0000000000d2'),
  ('00000000-0000-0000-0000-0000000000c3', 'web', '00000000-0000-0000-0000-0000000000d3');

-- the posting primitive
do $$ declare t uuid := economy.system_account('treasury'); a uuid := economy.account_of('00000000-0000-0000-0000-0000000000c1'); r json; begin
  r := economy.post('k1', 'test', null, null, null, jsonb_build_array(jsonb_build_object('account', a, 'delta', 100), jsonb_build_object('account', t, 'delta', -100)));
  assert not (r->>'replayed')::boolean;
  r := economy.post('k1', 'test', null, null, null, jsonb_build_array(jsonb_build_object('account', a, 'delta', 100), jsonb_build_object('account', t, 'delta', -100)));
  assert (r->>'replayed')::boolean, 'same key is a replay';
  assert (select balance from economy.accounts where id = a) = 100, 'replay does not pay twice';
end $$;
select t.expect_error($$select economy.post('k2', 'test', null, null, null, jsonb_build_array(jsonb_build_object('account', economy.account_of('00000000-0000-0000-0000-0000000000c1'), 'delta', 5)))$$, 'UNBALANCED');
select t.expect_error($$select economy.post('k3', 'test', null, null, null, jsonb_build_array(jsonb_build_object('account', economy.account_of('00000000-0000-0000-0000-0000000000c1'), 'delta', -500), jsonb_build_object('account', economy.system_account('treasury'), 'delta', 500)))$$, 'INSUFFICIENT_FUNDS');
do $$ begin assert (select balance from economy.accounts where member_id = '00000000-0000-0000-0000-0000000000c1') = 100, 'a failed posting leaves the balance alone';
  assert not exists (select 1 from economy.transactions where idem_key = 'k3'), 'a failed posting leaves no transaction'; end $$;
select t.expect_error($$update economy.ledger set delta = 1$$, 'append-only');
select t.expect_error($$delete from economy.transactions$$, 'append-only');

-- transfers with a fee
select t.as_user('00000000-0000-0000-0000-0000000000d1');
set role authenticated;
do $$ declare r json; begin
  r := public.app_pp_send('ben', 50, 'send-key-0001');
  assert (r->>'success')::boolean, 'send: ' || r;
  r := public.app_pp_send('ben', 50, 'send-key-0001');
  assert (r->>'replayed')::boolean, 'a repeated client key does not pay twice: ' || r;
  assert public.app_pp_send('Ann', 1, 'send-key-0002')->>'error' = 'SELF_TRANSFER';
  assert public.app_pp_send('Newbie', 1, 'send-key-0003')->>'error' = 'NO_SUCH_MEMBER', 'applicants cannot receive';
  assert public.app_pp_send('Ben', 1000, 'send-key-0004')->>'error' = 'INSUFFICIENT_FUNDS';
  assert public.app_pp_send('Ben', 0, 'send-key-0005')->>'error' = 'BAD_AMOUNT';
  assert (public.app_pp_summary()->>'balance')::bigint = 50;
end $$;
reset role;
do $$ begin
  assert (select balance from economy.accounts where member_id = '00000000-0000-0000-0000-0000000000c2') = 49, 'recipient gets amount minus the 2% fee';
  assert (select balance from economy.accounts where kind = 'fees') = 1, 'the fee goes to the fees account';
end $$;

-- applicants cannot spend
select t.as_user('00000000-0000-0000-0000-0000000000d3');
set role authenticated;
do $$ begin assert public.app_pp_send('Ann', 1, 'send-key-0006')->>'error' = 'NOT_A_MEMBER'; end $$;
reset role;

-- staff adjustments need the permission and a reason
select t.as_user('00000000-0000-0000-0000-0000000000d2');
set role authenticated;
select t.expect_error($$select public.staff_pp_adjust('00000000-0000-0000-0000-0000000000c2', 10, 'because')$$, '42501');
reset role;
insert into core.member_roles(member_id, role_id) values ('00000000-0000-0000-0000-0000000000c1', 'admin');
select t.as_user('00000000-0000-0000-0000-0000000000d1');
set role authenticated;
do $$ declare r json; begin
  assert public.staff_pp_adjust('00000000-0000-0000-0000-0000000000c2', 10, '')->>'error' = 'REASON_REQUIRED';
  r := public.staff_pp_adjust('00000000-0000-0000-0000-0000000000c2', 10, 'event prize');
  assert (r->>'success')::boolean, 'adjust: ' || r;
  assert public.staff_pp_adjust('00000000-0000-0000-0000-0000000000c2', -1000, 'fine')->>'error' = 'INSUFFICIENT_FUNDS';
end $$;
reset role;
do $$ begin assert (select count(*) from ops.audit_log where action = 'economy.adjust') = 1, 'only the successful adjustment is audited'; end $$;

-- daily rewards: streak, one claim per day, weekly reward
set role service_role;
do $$ declare r json; begin
  r := public.svc_claim_daily('00000000-0000-0000-0000-0000000000c2');
  assert (r->>'success')::boolean and (r->>'amount')::int = 3 and (r->>'streak')::int = 1, 'first day pays base+1: ' || r;
  r := public.svc_claim_daily('00000000-0000-0000-0000-0000000000c2');
  assert r->>'error' = 'ALREADY_CLAIMED';
  assert public.svc_claim_daily('00000000-0000-0000-0000-0000000000c3')->>'error' = 'NOT_A_MEMBER';
  assert public.svc_claim_weekly('00000000-0000-0000-0000-0000000000c2')->>'error' = 'NOT_AVAILABLE';
end $$;
reset role;
-- simulate a streak: Ann claimed the 5 previous days
insert into economy.reward_claims(member_id, kind, day, streak, amount)
  select '00000000-0000-0000-0000-0000000000c1', 'daily', economy.today() - g, 6 - g, 3 from generate_series(1, 5) g;
set role service_role;
do $$ declare r json; begin
  r := public.svc_claim_daily('00000000-0000-0000-0000-0000000000c1');
  assert (r->>'streak')::int = 6 and (r->>'amount')::int = 8, 'streak 6 hits the cap: ' || r;
  assert (r->>'bonus_item')::boolean, 'every third day adds an item';
end $$;
reset role;
-- weekly needs 4 claimed days within the current week: put 4 claims in this week for Ben
delete from economy.reward_claims where member_id = '00000000-0000-0000-0000-0000000000c2';
insert into economy.reward_claims(member_id, kind, day, streak, amount)
  select '00000000-0000-0000-0000-0000000000c2', 'daily', date_trunc('week', economy.today())::date + g, 1, 3
  from generate_series(0, 3) g where date_trunc('week', economy.today())::date + g <= economy.today();
do $$ begin
  if (select count(*) from economy.reward_claims where member_id = '00000000-0000-0000-0000-0000000000c2' and kind = 'daily') >= 4 then
    set local role service_role;
    assert (public.svc_claim_weekly('00000000-0000-0000-0000-0000000000c2')->>'amount')::int = 25, 'weekly reward';
    assert public.svc_claim_weekly('00000000-0000-0000-0000-0000000000c2')->>'error' = 'NOT_AVAILABLE', 'weekly pays once';
    reset role;
  else
    raise notice 'weekly reward test skipped: fewer than 4 days have passed in this week';
  end if;
end $$;

-- the money invariants hold across everything above
do $$ begin
  assert (select coalesce(sum(delta), 0) from economy.ledger) = 0, 'the whole ledger sums to zero';
  assert not exists (select 1 from economy.ledger group by tx_id having sum(delta) <> 0), 'every transaction sums to zero';
  assert (select coalesce(sum(balance), 0) from economy.accounts) = 0, 'all balances sum to zero';
  assert not exists (select 1 from economy.accounts a where a.balance <> coalesce((select sum(delta) from economy.ledger l where l.account_id = a.id), 0)), 'balances match the ledger';
  assert not exists (select 1 from economy.accounts where kind = 'member' and balance < 0), 'no negative member balance';
end $$;
