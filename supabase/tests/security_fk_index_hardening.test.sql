\set ON_ERROR_STOP on

-- Verify the exposed roles cannot invoke the SECURITY DEFINER event-trigger function.
do $$
begin
  if has_function_privilege('anon', 'public.rls_auto_enable()', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.rls_auto_enable()', 'EXECUTE')
     or has_function_privilege('public', 'public.rls_auto_enable()', 'EXECUTE') then
    raise exception 'RLS event-trigger function remains executable by public API roles';
  end if;
end
$$;

-- Existing event-trigger invocation must continue working after EXECUTE is revoked.
create event trigger test_rls_auto_enable_after_revoke
  on ddl_command_end
  execute function public.rls_auto_enable();

create table public.rls_auto_enable_probe (id bigint primary key);

do $$
declare
  enabled boolean;
begin
  select c.relrowsecurity into enabled
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relname = 'rls_auto_enable_probe';

  if enabled is distinct from true then
    raise exception 'RLS event trigger stopped working after EXECUTE revoke';
  end if;
end
$$;

drop table public.rls_auto_enable_probe;
drop event trigger test_rls_auto_enable_after_revoke;

-- All twelve FK indexes flagged by the production advisor must exist.
do $$
declare
  v_count integer;
begin
  select count(*) into v_count
  from pg_indexes
  where schemaname = 'public'
    and indexname in (
      'invitation_publications_published_by_idx',
      'invitation_publications_version_fk_idx',
      'invitation_versions_created_by_idx',
      'invitations_created_by_idx',
      'invitations_current_version_fk_idx',
      'invitations_template_event_type_fk_idx',
      'invitations_template_version_fk_idx',
      'slug_registry_created_by_idx',
      'slug_registry_redirect_fk_idx',
      'template_versions_created_by_idx',
      'templates_created_by_idx',
      'templates_current_version_fk_idx'
    );

  if v_count <> 12 then
    raise exception 'Expected 12 covering FK indexes, found %', v_count;
  end if;
end
$$;

select 'security and FK index hardening tests passed' as result;
