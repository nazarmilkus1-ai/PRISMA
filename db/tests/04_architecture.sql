\set ON_ERROR_STOP on
-- Architecture gate: these rules hold for every migration present and fail the build when a new one breaks them.
do $$ declare bad text; begin
  select string_agg(p.proname, ', ') into bad from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname !~ '^(app|staff|svc|pub)_';
  assert bad is null, 'public functions must be named app_/staff_/svc_/pub_: ' || coalesce(bad, '');

  select string_agg(p.proname, ', ') into bad from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname in ('public', 'core', 'economy', 'story', 'social', 'content', 'ops')
     and p.prokind = 'f' and p.prosecdef and not coalesce('search_path=""' = any (p.proconfig), false);
  assert bad is null, 'security definer functions must pin search_path: ' || coalesce(bad, '');

  select string_agg(p.proname, ', ') into bad from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname ~ '^(app|staff|svc)_' and has_function_privilege('anon', p.oid, 'EXECUTE');
  assert bad is null, 'anonymous callers must only reach pub_ functions: ' || coalesce(bad, '');

  select string_agg(p.proname, ', ') into bad from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname ~ '^svc_' and has_function_privilege('authenticated', p.oid, 'EXECUTE');
  assert bad is null, 'svc_ functions are for service_role only: ' || coalesce(bad, '');

  select string_agg(p.proname, ', ') into bad from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname ~ '^(app|staff)_' and has_function_privilege('service_role', p.oid, 'EXECUTE');
  assert bad is null, 'app_/staff_ functions must not be callable with the service key: ' || coalesce(bad, '');

  select string_agg(p.proname, ', ') into bad from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname ~ '^staff_' and pg_get_functiondef(p.oid) not like '%core.require(%';
  assert bad is null, 'staff_ functions must call core.require: ' || coalesce(bad, '');

  select string_agg(c.relnamespace::regnamespace || '.' || c.relname, ', ') into bad from pg_class c
   where c.relkind = 'r' and c.relnamespace::regnamespace::text in ('core', 'economy', 'story', 'social', 'content', 'ops') and not c.relrowsecurity;
  assert bad is null, 'every table must have row level security enabled: ' || coalesce(bad, '');

  select string_agg(c.relname, ', ') into bad from pg_class c where c.relkind = 'r' and c.relnamespace = 'public'::regnamespace;
  assert bad is null, 'no tables in public (they would be exposed): ' || coalesce(bad, '');

  select string_agg(c.relnamespace::regnamespace || '.' || c.relname, ', ') into bad from pg_class c
   where c.relkind = 'r' and c.relnamespace::regnamespace::text in ('core', 'economy', 'story', 'social', 'content', 'ops')
     and (has_table_privilege('anon', c.oid, 'SELECT') or has_table_privilege('authenticated', c.oid, 'SELECT'));
  assert bad is null, 'client roles must have no table access: ' || coalesce(bad, '');
end $$;
