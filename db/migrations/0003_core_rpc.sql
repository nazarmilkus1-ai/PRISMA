-- ORVEX 3.0.0 / 0003 core RPC. Prefixes: app_ (signed-in member), staff_ (permission checked inside), svc_ (service_role only), pub_ (anyone, read only).

create or replace function public.app_register(p_name text) returns json
language plpgsql security definer set search_path = '' as
$$
declare uid uuid := (select auth.uid()); me uuid; clean text := btrim(coalesce(p_name, ''));
begin
  if uid is null then return core.json_error('NOT_SIGNED_IN'); end if;
  me := core.caller();
  if me is not null then return json_build_object('success', true, 'member_id', me, 'created', false); end if;
  if char_length(clean) < 2 or char_length(clean) > 32 then return core.json_error('BAD_NAME'); end if;
  if exists (select 1 from core.members where lower(display_name) = lower(clean)) then return core.json_error('NAME_TAKEN'); end if;
  insert into core.members(display_name) values (clean) returning id into me;
  insert into core.identities(member_id, kind, external_id) values (me, 'web', uid::text);
  return json_build_object('success', true, 'member_id', me, 'created', true);
end
$$;

create or replace function public.app_me() returns json
language plpgsql stable security definer set search_path = '' as
$$
declare me uuid := core.caller(); m core.members;
begin
  if me is null then return core.json_error('NOT_REGISTERED'); end if;
  select * into m from core.members where id = me;
  return json_build_object('success', true,
    'id', m.id, 'display_name', m.display_name, 'status', m.status, 'joined_at', m.joined_at,
    'identities', coalesce((select json_agg(json_build_object('kind', i.kind, 'external_id', i.external_id) order by i.kind)
                            from core.identities i where i.member_id = me and i.kind <> 'web'), '[]'::json),
    'roles', coalesce((select json_agg(r.role_id order by r.role_id) from core.member_roles r where r.member_id = me), '[]'::json),
    'banned', core.is_banned(me));
end
$$;

create or replace function public.app_create_link_code(p_purpose text) returns json
language plpgsql security definer set search_path = '' as
$$
declare me uuid := core.caller(); raw text; ttl bigint := coalesce(ops.setting_int('link.code_ttl_minutes'), 10);
begin
  if me is null then return core.json_error('NOT_REGISTERED'); end if;
  if p_purpose not in ('telegram', 'minecraft') then return core.json_error('BAD_PURPOSE'); end if;
  delete from core.link_codes where member_id = me and used_at is null;
  raw := upper(substr(translate(encode(extensions.gen_random_bytes(12), 'base64'), '+/=Oo0Il1', 'XYZ'), 1, 8));
  insert into core.link_codes(code_hash, member_id, purpose, expires_at)
    values (encode(extensions.digest(raw, 'sha256'), 'hex'), me, p_purpose, now() + make_interval(mins => ttl::int));
  return json_build_object('success', true, 'code', raw, 'expires_in_minutes', ttl);
end
$$;

create or replace function public.app_submit_application(p_answers jsonb) returns json
language plpgsql security definer set search_path = '' as
$$
declare me uuid := core.caller(); m core.members; app uuid;
begin
  if me is null then return core.json_error('NOT_REGISTERED'); end if;
  select * into m from core.members where id = me;
  if m.status <> 'applicant' then return core.json_error('ALREADY_MEMBER'); end if;
  if jsonb_typeof(p_answers) <> 'object' or p_answers = '{}'::jsonb then return core.json_error('EMPTY_APPLICATION'); end if;
  if exists (select 1 from core.applications where member_id = me and status = 'pending') then return core.json_error('ALREADY_PENDING'); end if;
  insert into core.applications(member_id, answers) values (me, p_answers) returning id into app;
  perform ops.emit('bot', 'application.submitted', jsonb_build_object('application_id', app, 'member', m.display_name), 'app-submitted-' || app);
  return json_build_object('success', true, 'application_id', app);
end
$$;

create or replace function public.staff_review_application(p_application uuid, p_accept boolean, p_note text default null) returns json
language plpgsql security definer set search_path = '' as
$$
declare me uuid := core.require('applications.review'); a core.applications; m core.members;
begin
  select * into a from core.applications where id = p_application for update;
  if not found then return core.json_error('NOT_FOUND'); end if;
  if a.status <> 'pending' then return core.json_error('ALREADY_REVIEWED'); end if;
  update core.applications set status = case when p_accept then 'accepted' else 'rejected' end, reviewed_by = me, reviewed_at = now(), note = p_note where id = a.id;
  if p_accept then update core.members set status = 'member', joined_at = coalesce(joined_at, now()) where id = a.member_id; end if;
  select * into m from core.members where id = a.member_id;
  perform ops.audit(me, case when p_accept then 'application.accept' else 'application.reject' end, 'application', a.id::text, p_note, null,
                    jsonb_build_object('member', m.display_name));
  perform ops.emit('bot', 'application.reviewed', jsonb_build_object('member_id', m.id, 'member', m.display_name, 'accepted', p_accept, 'note', p_note), 'app-reviewed-' || a.id);
  return json_build_object('success', true, 'status', case when p_accept then 'accepted' else 'rejected' end);
end
$$;

create or replace function public.staff_issue_sanction(p_member uuid, p_kind text, p_reason text, p_hours integer default null) returns json
language plpgsql security definer set search_path = '' as
$$
declare me uuid := core.require('moderation.sanction'); s uuid;
begin
  if p_kind not in ('warn', 'mute', 'ban') then return core.json_error('BAD_KIND'); end if;
  if not exists (select 1 from core.members where id = p_member) then return core.json_error('NOT_FOUND'); end if;
  if p_member = me then return core.json_error('SELF_SANCTION'); end if;
  insert into core.sanctions(member_id, kind, reason, issued_by, expires_at)
    values (p_member, p_kind, p_reason, me, case when p_hours is null then null else now() + make_interval(hours => p_hours) end) returning id into s;
  perform ops.audit(me, 'sanction.' || p_kind, 'member', p_member::text, p_reason, null, jsonb_build_object('sanction', s, 'hours', p_hours));
  perform ops.emit('plugin', 'sanction.issued', jsonb_build_object('member_id', p_member, 'kind', p_kind), 'sanction-' || s);
  return json_build_object('success', true, 'sanction_id', s);
end
$$;

create or replace function public.staff_revoke_sanction(p_sanction uuid, p_reason text) returns json
language plpgsql security definer set search_path = '' as
$$
declare me uuid := core.require('moderation.sanction'); s core.sanctions;
begin
  select * into s from core.sanctions where id = p_sanction for update;
  if not found then return core.json_error('NOT_FOUND'); end if;
  if s.revoked_at is not null then return core.json_error('ALREADY_REVOKED'); end if;
  update core.sanctions set revoked_at = now(), revoked_by = me where id = s.id;
  perform ops.audit(me, 'sanction.revoke', 'member', s.member_id::text, p_reason, null, jsonb_build_object('sanction', s.id));
  return json_build_object('success', true);
end
$$;

create or replace function public.staff_grant_role(p_member uuid, p_role text, p_grant boolean default true) returns json
language plpgsql security definer set search_path = '' as
$$
declare me uuid := core.require('roles.manage');
begin
  if not exists (select 1 from core.roles where id = p_role) then return core.json_error('NO_SUCH_ROLE'); end if;
  if p_role = 'owner' and not core.has_permission(me, '*') then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  if p_grant then
    insert into core.member_roles(member_id, role_id, granted_by) values (p_member, p_role, me) on conflict do nothing;
  else
    delete from core.member_roles where member_id = p_member and role_id = p_role;
  end if;
  perform ops.audit(me, case when p_grant then 'role.grant' else 'role.revoke' end, 'member', p_member::text, p_role);
  return json_build_object('success', true);
end
$$;

create or replace function public.staff_list_applications(p_status text default 'pending', p_limit integer default 50) returns json
language plpgsql stable security definer set search_path = '' as
$$
declare me uuid := core.require('applications.review');
begin
  return json_build_object('success', true, 'items', coalesce((
    select json_agg(x) from (
      select a.id, a.status, a.created_at, a.answers, m.display_name, m.id as member_id
      from core.applications a join core.members m on m.id = a.member_id
      where a.status = p_status order by a.created_at limit least(greatest(p_limit, 1), 200)) x), '[]'::json));
end
$$;

-- Trusted services ------------------------------------------------------------------------------------------------

create or replace function public.svc_link_identity(p_code text, p_kind text, p_external_id text) returns json
language plpgsql security definer set search_path = '' as
$$
declare c core.link_codes;
begin
  if p_kind not in ('telegram', 'minecraft_java', 'minecraft_bedrock') then return core.json_error('BAD_KIND'); end if;
  select * into c from core.link_codes where code_hash = encode(extensions.digest(upper(btrim(p_code)), 'sha256'), 'hex') for update;
  if not found or c.used_at is not null or c.expires_at < now() then return core.json_error('BAD_CODE'); end if;
  if (c.purpose = 'telegram') <> (p_kind = 'telegram') then return core.json_error('WRONG_PURPOSE'); end if;
  if exists (select 1 from core.identities where kind = p_kind and external_id = p_external_id) then return core.json_error('IDENTITY_TAKEN'); end if;
  if exists (select 1 from core.identities where member_id = c.member_id and kind = p_kind) then return core.json_error('ALREADY_LINKED'); end if;
  insert into core.identities(member_id, kind, external_id) values (c.member_id, p_kind, p_external_id);
  update core.link_codes set used_at = now() where code_hash = c.code_hash;
  return json_build_object('success', true, 'member_id', c.member_id,
    'display_name', (select display_name from core.members where id = c.member_id));
end
$$;

create or replace function public.svc_member_by_identity(p_kind text, p_external_id text) returns json
language plpgsql stable security definer set search_path = '' as
$$
declare m core.members;
begin
  select m2.* into m from core.members m2 join core.identities i on i.member_id = m2.id where i.kind = p_kind and i.external_id = p_external_id;
  if not found then return core.json_error('NOT_LINKED'); end if;
  return json_build_object('success', true, 'id', m.id, 'display_name', m.display_name, 'status', m.status,
    'roles', coalesce((select json_agg(role_id) from core.member_roles where member_id = m.id), '[]'::json));
end
$$;

-- The one place that decides who may join the game server.
create or replace function public.svc_game_access(p_kind text, p_external_id text) returns json
language plpgsql stable security definer set search_path = '' as
$$
declare m core.members;
begin
  select m2.* into m from core.members m2 join core.identities i on i.member_id = m2.id where i.kind = p_kind and i.external_id = p_external_id;
  if not found then return json_build_object('success', true, 'allowed', false, 'reason', 'NOT_LINKED'); end if;
  if m.status <> 'member' then return json_build_object('success', true, 'allowed', false, 'reason', 'NOT_ACCEPTED'); end if;
  if core.is_banned(m.id) then return json_build_object('success', true, 'allowed', false, 'reason', 'BANNED'); end if;
  return json_build_object('success', true, 'allowed', true, 'member_id', m.id, 'display_name', m.display_name);
end
$$;

create or replace function public.svc_outbox_claim(p_target text, p_limit integer default 20) returns json
language plpgsql security definer set search_path = '' as
$$
declare items json;
begin
  with picked as (
    select id from ops.outbox
    where target = p_target and available_at <= now()
      and (status = 'pending' or (status = 'claimed' and claimed_at < now() - interval '2 minutes'))
    order by id limit least(greatest(p_limit, 1), 100) for update skip locked),
  upd as (
    update ops.outbox o set status = 'claimed', claimed_at = now(), attempts = o.attempts + 1
    from picked where o.id = picked.id returning o.id, o.topic, o.payload, o.attempts)
  select coalesce(json_agg(upd order by upd.id), '[]'::json) into items from upd;
  return json_build_object('success', true, 'items', items);
end
$$;

create or replace function public.svc_outbox_ack(p_ids bigint[], p_ok boolean default true) returns json
language plpgsql security definer set search_path = '' as
$$
begin
  update ops.outbox set status = case when p_ok then 'done' when attempts >= 5 then 'failed' else 'pending' end,
    done_at = case when p_ok then now() end, available_at = case when p_ok then available_at else now() + interval '30 seconds' end
  where id = any (p_ids) and status = 'claimed';
  return json_build_object('success', true);
end
$$;

-- Public, read only, no personal data.
create or replace function public.pub_overview() returns json
language sql stable security definer set search_path = '' as
$$ select json_build_object('members', (select count(*) from core.members where status = 'member'), 'version', '3.0.0') $$;

-- Explicit grants: nothing is executable unless listed here.
revoke all on all functions in schema public from public, anon, authenticated, service_role;
grant execute on function public.app_register(text), public.app_me(), public.app_create_link_code(text), public.app_submit_application(jsonb) to authenticated;
grant execute on function public.staff_review_application(uuid, boolean, text), public.staff_issue_sanction(uuid, text, text, integer),
  public.staff_revoke_sanction(uuid, text), public.staff_grant_role(uuid, text, boolean), public.staff_list_applications(text, integer) to authenticated;
grant execute on function public.svc_link_identity(text, text, text), public.svc_member_by_identity(text, text), public.svc_game_access(text, text),
  public.svc_outbox_claim(text, integer), public.svc_outbox_ack(bigint[], boolean) to service_role;
grant execute on function public.pub_overview() to anon, authenticated, service_role;
