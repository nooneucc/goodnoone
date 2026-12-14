\set ON_ERROR_STOP on

-- Test catalog visibility and write restrictions using the first test user from identity_workspace.test.sql.
insert into public.event_types (code, name, is_active, sort_order)
values ('hidden_test_type', 'Hidden Test Type', false, 10000)
on conflict (code) do nothing;

insert into public.templates (id, event_type_id, code, name, status, created_by)
select
  'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
  id,
  'test-wedding-template',
  'Test Wedding Template',
  'draft',
  '11111111-1111-4111-8111-111111111111'
from public.event_types where code = 'wedding';

insert into public.template_versions (
  id, template_id, version, schema_json, default_data_json, theme_json, validation_json, created_by
) values (
  'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
  'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
  1,
  '{"sections":[]}'::jsonb,
  '{"event":{"startsAt":null,"endsAt":null,"timezone":"Asia/Jakarta"}}'::jsonb,
  '{}'::jsonb,
  '{}'::jsonb,
  '11111111-1111-4111-8111-111111111111'
);

-- Active templates cannot point at a draft version.
do $$
declare
  rejected boolean := false;
begin
  begin
    update public.templates
    set status = 'active',
        current_version_id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
    where id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  exception when check_violation then
    rejected := true;
  end;

  if not rejected then
    raise exception 'An active template accepted an unpublished version';
  end if;
end
$$;

-- Publish the version, then activate the template in a separate transaction step.
update public.template_versions
set published_at = now()
where id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';

update public.templates
set status = 'active',
    current_version_id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
where id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';

-- A published version cannot be edited or deleted, even by an elevated role.
do $$
declare
  update_rejected boolean := false;
  delete_rejected boolean := false;
begin
  begin
    update public.template_versions
    set schema_json = '{"sections":[{"key":"changed"}]}'::jsonb
    where id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
  exception when object_not_in_prerequisite_state then
    update_rejected := true;
  end;

  begin
    delete from public.template_versions
    where id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
  exception when object_not_in_prerequisite_state then
    delete_rejected := true;
  end;

  if not update_rejected or not delete_rejected then
    raise exception 'Published template version mutation was not blocked';
  end if;
end
$$;

-- Authenticated users see only active event types, active templates, and published versions.
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-4111-8111-111111111111';

do $$
declare
  event_count integer;
  hidden_count integer;
  template_count integer;
  version_count integer;
begin
  select count(*) into event_count from public.event_types;
  select count(*) into hidden_count from public.event_types where code = 'hidden_test_type';
  select count(*) into template_count from public.templates;
  select count(*) into version_count from public.template_versions;

  if event_count < 10 then
    raise exception 'Expected seeded event types; saw %', event_count;
  end if;
  if hidden_count <> 0 then
    raise exception 'Inactive event type was visible to authenticated users';
  end if;
  if template_count <> 1 or version_count <> 1 then
    raise exception 'Expected one active template and one published version; got templates %, versions %', template_count, version_count;
  end if;

  begin
    insert into public.event_types (code, name) values ('client_injected', 'Client Injected');
    raise exception 'Authenticated user unexpectedly inserted an event type';
  exception when insufficient_privilege then
    null;
  end;

  begin
    insert into public.templates (event_type_id, code, name)
    select id, 'client-template', 'Client Template'
    from public.event_types where code = 'wedding';
    raise exception 'Authenticated user unexpectedly inserted a template';
  exception when insufficient_privilege then
    null;
  end;
end
$$;

reset role;

-- Anonymous clients receive no table privileges.
set role anon;
do $$
declare
  rejected boolean := false;
begin
  begin
    perform count(*) from public.event_types;
  exception when insufficient_privilege then
    rejected := true;
  end;

  if not rejected then
    raise exception 'Anonymous role unexpectedly accessed event catalog';
  end if;
end
$$;
reset role;

select 'event_catalog_templates tests passed' as result;
