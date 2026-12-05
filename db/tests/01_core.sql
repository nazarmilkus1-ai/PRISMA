\set ON_ERROR_STOP on
-- fixed ids
select set_config('t.admin', '00000000-0000-0000-0000-0000000000a1', false), set_config('t.p1', '00000000-0000-0000-0000-0000000000b1', false), set_config('t.p2', '00000000-0000-0000-0000-0000000000b2', false);

-- bootstrap an owner the way the first install does: directly, as the database owner
insert into core.members(id, display_name, status, joined_at) values ('00000000-0000-0000-0000-0000000000f1', 'Root', 'member', now());
insert into core.identities(member_id, kind, external_id) values ('00000000-0000-0000-0000-0000000000f1', 'web', current_setting('t.admin'));
insert into core.member_roles(member_id, role_id) values ('00000000-0000-0000-0000-0000000000f1', 'owner');

-- registration
set role authenticated;
select t.as_user(current_setting('t.p1')::uuid);
do $$ declare r json; begin
  r := public.app_register('  Alex  ');
  assert (r->>'success')::boolean and (r->>'created')::boolean, 'register: ' || r;
  r := public.app_register('Alex');
  assert not (r->>'created')::boolean, 'register is idempotent';
  assert public.app_me()->>'display_name' = 'Alex', 'name is trimmed';
  assert public.app_me()->>'status' = 'applicant';
end $$;
select t.as_user(current_setting('t.p2')::uuid);
do $$ declare r json; begin
  r := public.app_register('alex');
  assert r->>'error' = 'NAME_TAKEN', 'names are unique ignoring case: ' || r;
  r := public.app_register('B');
  assert r->>'error' = 'BAD_NAME';
  r := public.app_register('Bob');
  assert (r->>'success')::boolean;
end $$;

-- applications
select t.as_user(current_setting('t.p1')::uuid);
do $$ declare r json; begin
  r := public.app_submit_application('{}'::jsonb);
  assert r->>'error' = 'EMPTY_APPLICATION';
  r := public.app_submit_application('{"why":"play"}'::jsonb);
  assert (r->>'success')::boolean, 'submit: ' || r;
  r := public.app_submit_application('{"why":"again"}'::jsonb);
  assert r->>'error' = 'ALREADY_PENDING';
end $$;
-- a normal member cannot review
select t.expect_error($$select public.staff_review_application(gen_random_uuid(), true)$$, '42501');
select t.expect_error($$select public.staff_list_applications()$$, 'FORBIDDEN');

-- staff review
select t.as_user(current_setting('t.admin')::uuid);
do $$ declare app uuid; r json; begin
  app := ((public.staff_list_applications()->'items'->0)->>'id')::uuid;
  assert app is not null, 'pending application is listed';
  r := public.staff_review_application(app, true, 'welcome');
  assert (r->>'success')::boolean, 'review: ' || r;
  r := public.staff_review_application(app, false);
  assert r->>'error' = 'ALREADY_REVIEWED';
end $$;
select t.as_user(current_setting('t.p1')::uuid);
do $$ begin assert public.app_me()->>'status' = 'member', 'accepted applicant becomes a member'; end $$;

-- link codes: telegram and minecraft
do $$ declare c json; r json; begin
  c := public.app_create_link_code('telegram');
  assert (c->>'success')::boolean;
  assert length(c->>'code') = 8, 'code length';
  perform set_config('t.code', c->>'code', false);
end $$;
reset role;
set role service_role;
do $$ declare r json; begin
  r := public.svc_link_identity('wrong', 'telegram', '111');
  assert r->>'error' = 'BAD_CODE';
  r := public.svc_link_identity(current_setting('t.code'), 'minecraft_java', 'uuid-1');
  assert r->>'error' = 'WRONG_PURPOSE', 'telegram code cannot link minecraft: ' || r;
  r := public.svc_link_identity(lower(current_setting('t.code')), 'telegram', '111');
  assert (r->>'success')::boolean, 'codes ignore case: ' || r;
  r := public.svc_link_identity(current_setting('t.code'), 'telegram', '222');
  assert r->>'error' = 'BAD_CODE', 'codes are single use';
  assert public.svc_member_by_identity('telegram', '111')->>'display_name' = 'Alex';
  assert public.svc_member_by_identity('telegram', '999')->>'error' = 'NOT_LINKED';
end $$;
reset role;
select t.as_user(current_setting('t.p1')::uuid);
set role authenticated;
do $$ declare c json; begin
  c := public.app_create_link_code('minecraft');
  perform set_config('t.code2', c->>'code', false);
end $$;
reset role; set role service_role;
do $$ declare r json; begin
  r := public.svc_link_identity(current_setting('t.code2'), 'minecraft_java', 'mc-uuid-1');
  assert (r->>'success')::boolean, 'minecraft link: ' || r;
  r := public.svc_game_access('minecraft_java', 'mc-uuid-1');
  assert (r->>'allowed')::boolean, 'accepted linked member may join: ' || r;
  r := public.svc_game_access('minecraft_java', 'unknown');
  assert not (r->>'allowed')::boolean and r->>'reason' = 'NOT_LINKED';
end $$;
reset role;

-- sanctions and game access
select set_config('t.alex', (select id::text from core.members where display_name = 'Alex'), false),
       set_config('t.root', (select id::text from core.members where display_name = 'Root'), false);
select t.as_user(current_setting('t.admin')::uuid);
set role authenticated;
do $$ declare r json; s uuid; begin
  r := public.staff_issue_sanction(current_setting('t.alex')::uuid, 'ban', 'cheating', 24);
  assert (r->>'success')::boolean, 'ban: ' || r;
  s := (r->>'sanction_id')::uuid;
  perform set_config('t.sanction', s::text, false);
  r := public.staff_issue_sanction(current_setting('t.root')::uuid, 'ban', 'self', null);
  assert r->>'error' = 'SELF_SANCTION';
end $$;
reset role;
do $$ begin assert (select count(*) from ops.audit_log where action = 'sanction.ban') = 1, 'sanctions are audited'; end $$;
reset role; set role service_role;
do $$ begin assert public.svc_game_access('minecraft_java', 'mc-uuid-1')->>'reason' = 'BANNED', 'banned member cannot join'; end $$;
reset role;
select t.as_user(current_setting('t.admin')::uuid);
set role authenticated;
do $$ begin perform public.staff_revoke_sanction(current_setting('t.sanction')::uuid, 'appeal accepted'); end $$;
reset role; set role service_role;
do $$ begin assert (public.svc_game_access('minecraft_java', 'mc-uuid-1')->>'allowed')::boolean, 'revoked ban restores access'; end $$;
reset role;

-- roles
select t.as_user(current_setting('t.p1')::uuid);
set role authenticated;
select t.expect_error($$select public.staff_grant_role(gen_random_uuid(), 'admin')$$, '42501');
reset role;

-- outbox: events were produced and are delivered at least once, acknowledged once
set role service_role;
do $$ declare batch json; ids bigint[]; begin
  batch := public.svc_outbox_claim('bot', 10);
  assert json_array_length(batch->'items') >= 2, 'bot has events: ' || batch;
  select array_agg((x->>'id')::bigint) into ids from json_array_elements(batch->'items') x;
  perform set_config('t.ids', ids::text, false);
  perform set_config('t.n', json_array_length(batch->'items')::text, false);
  assert json_array_length(public.svc_outbox_claim('bot', 10)->'items') = 0, 'claimed events are not handed out twice';
  perform public.svc_outbox_ack(ids, false);
end $$;
reset role;
update ops.outbox set available_at = now() where id = any (current_setting('t.ids')::bigint[]);
set role service_role;
do $$ begin
  assert json_array_length(public.svc_outbox_claim('bot', 10)->'items') = current_setting('t.n')::int, 'failed events come back';
  perform public.svc_outbox_ack(current_setting('t.ids')::bigint[], true);
  assert json_array_length(public.svc_outbox_claim('bot', 10)->'items') = 0;
end $$;
reset role;

-- permissions: tables and internal functions are closed
set role authenticated;
select t.expect_error($$select * from core.members$$, 'permission denied');
select t.expect_error($$select ops.emit('bot', 'x', '{}')$$, 'permission denied');
select t.expect_error($$select public.svc_game_access('telegram', '1')$$, 'permission denied');
reset role;
set role anon;
select t.expect_error($$select public.app_me()$$, 'permission denied');
do $$ begin assert (public.pub_overview()->>'version') = '3.0.0'; end $$;
reset role;

-- the audit log is append-only
select t.expect_error($$update ops.audit_log set reason = 'x'$$, 'append-only');
select t.expect_error($$delete from ops.audit_log$$, 'append-only');
