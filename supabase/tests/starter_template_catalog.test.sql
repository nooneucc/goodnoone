\set ON_ERROR_STOP on

do $$
declare
  v_event_count integer;
  v_template_count integer;
  v_invalid_count integer;
begin
  select count(*) into v_event_count from public.event_types where is_active;
  select count(*) into v_template_count from public.templates
    where code like 'starter-%' and status = 'active';

  if v_event_count <> 16 or v_template_count <> v_event_count then
    raise exception 'Expected one starter template per active event type; events %, templates %',
      v_event_count, v_template_count;
  end if;

  select count(*) into v_invalid_count
  from public.templates t
  left join public.template_versions tv
    on tv.template_id = t.id and tv.id = t.current_version_id
  where t.code like 'starter-%'
    and (t.status <> 'active' or t.current_version_id is null or tv.id is null
      or tv.published_at is null
      or jsonb_typeof(tv.schema_json) <> 'object'
      or jsonb_typeof(tv.default_data_json) <> 'object');

  if v_invalid_count <> 0 then
    raise exception 'Starter templates have invalid current versions: %', v_invalid_count;
  end if;
end
$$;

set role authenticated;
set request.jwt.claim.sub = '11111111-1111-4111-8111-111111111111';

do $$
declare
  v_visible integer;
  v_published integer;
begin
  select count(*) into v_visible from public.templates where code like 'starter-%';
  select count(*) into v_published
  from public.template_versions tv
  join public.templates t on t.id = tv.template_id
  where t.code like 'starter-%' and tv.published_at is not null;

  if v_visible <> 16 or v_published <> 16 then
    raise exception 'Authenticated catalog should expose 16 published starter templates; got %, %',
      v_visible, v_published;
  end if;
end
$$;

reset role;
set role anon;
do $$
declare rejected boolean := false;
begin
  begin
    perform count(*) from public.templates where code like 'starter-%';
  exception when insufficient_privilege then
    rejected := true;
  end;
  if not rejected then raise exception 'Anonymous role unexpectedly accessed starter templates'; end if;
end
$$;
reset role;

select 'starter_template_catalog tests passed' as result;
