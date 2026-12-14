\set ON_ERROR_STOP on

-- User 2 owns workspace-two and is an editor. The active test template is seeded
-- by event_catalog_templates.test.sql.
set role authenticated;
set request.jwt.claim.sub = '22222222-2222-4222-8222-222222222222';

do $$
declare
  v_workspace_id uuid;
  v_event_type_id uuid;
  v_template_id uuid;
  v_template_version_id uuid;
  v_expected_default jsonb;
  v_invitation_id uuid;
  v_version_id uuid;
  v_current_version_id uuid;
  v_version_number integer;
  v_count integer;
begin
  select id into v_workspace_id from public.workspaces where slug = 'workspace-two';
  select id into v_event_type_id from public.event_types where code = 'wedding';
  select id, current_version_id into v_template_id, v_template_version_id
  from public.templates where code = 'test-wedding-template' and status = 'active';
  select default_data_json into v_expected_default
  from public.template_versions where id = v_template_version_id;

  select c.invitation_id, c.version_id, c.version_number
    into v_invitation_id, v_version_id, v_version_number
  from public.create_invitation_draft(
    v_workspace_id,
    v_event_type_id,
    v_template_id,
    v_template_version_id,
    'Draft Atomic Pertama',
    '2027-06-12 09:00:00+07',
    '2027-06-12 12:00:00+07',
    'Asia/Jakarta'
  ) c;

  if v_invitation_id is null or v_version_id is null or v_version_number <> 1 then
    raise exception 'Draft RPC did not return the initial invitation/version';
  end if;

  select current_version_id into v_current_version_id
  from public.invitations where id = v_invitation_id;

  if v_current_version_id <> v_version_id then
    raise exception 'Invitation current_version_id does not reference initial snapshot';
  end if;

  select count(*) into v_count
  from public.invitation_versions
  where invitation_id = v_invitation_id and version = 1
    and (content_json - 'event') = (v_expected_default - 'event')
    and (content_json #>> '{event,startsAt}')::timestamptz = '2027-06-12 09:00:00+07'::timestamptz
    and (content_json #>> '{event,endsAt}')::timestamptz = '2027-06-12 12:00:00+07'::timestamptz
    and content_json #>> '{event,timezone}' = 'Asia/Jakarta'
    and created_by = auth.uid();

  if v_count <> 1 then
    raise exception 'Initial immutable snapshot did not copy the published template defaults';
  end if;

  select count(*) into v_count
  from public.invitation_settings
  where invitation_id = v_invitation_id
    and rsvp_enabled = false
    and rsvp_mode = 'public';

  if v_count <> 1 then
    raise exception 'Default RSVP settings were not created atomically';
  end if;

  select count(*) into v_count
  from public.invitations
  where id = v_invitation_id
    and publication_status = 'draft'
    and title = 'Draft Atomic Pertama';

  if v_count <> 1 then
    raise exception 'New invitation is not in draft state';
  end if;

end
$$;

-- A viewer cannot use the draft RPC.
set request.jwt.claim.sub = '33333333-3333-4333-8333-333333333333';
do $$
declare
  v_workspace_id uuid;
  v_event_type_id uuid;
  v_template_id uuid;
  v_template_version_id uuid;
  rejected boolean := false;
begin
  select id into v_workspace_id from public.workspaces where slug = 'workspace-two';
  select id into v_event_type_id from public.event_types where code = 'wedding';
  select id, current_version_id into v_template_id, v_template_version_id
  from public.templates where code = 'test-wedding-template';

  begin
    perform * from public.create_invitation_draft(
      v_workspace_id, v_event_type_id, v_template_id, v_template_version_id,
      'Viewer Draft', null, null, 'Asia/Jakarta'
    );
  exception when insufficient_privilege then
    rejected := true;
  end;

  if not rejected then
    raise exception 'Viewer unexpectedly created an invitation draft';
  end if;
end
$$;

reset role;

set role anon;
do $$
declare
  rejected boolean := false;
begin
  begin
    perform * from public.create_invitation_draft(
      gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
      'Anonymous Draft', null, null, 'Asia/Jakarta'
    );
  exception when insufficient_privilege then
    rejected := true;
  end;
  if not rejected then
    raise exception 'Anonymous user unexpectedly executed draft RPC';
  end if;
end
$$;
reset role;

select 'invitation_draft_rpc tests passed' as result;
