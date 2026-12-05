create schema if not exists t;
grant usage on schema t to public;
create or replace function t.as_user(p uuid) returns void language plpgsql as
$$ begin perform set_config('request.jwt.claim.sub', coalesce(p::text, ''), false); end $$;
-- expect_error(sql, sqlstate_or_message_fragment)
create or replace function t.expect_error(p_sql text, p_fragment text) returns void language plpgsql as
$$
begin
  begin
    execute p_sql;
  exception when others then
    if sqlerrm like '%' || p_fragment || '%' or sqlstate = p_fragment then return; end if;
    raise exception 'expected error containing %, got: % (%)', p_fragment, sqlerrm, sqlstate;
  end;
  raise exception 'expected an error containing % but the statement succeeded: %', p_fragment, p_sql;
end
$$;
