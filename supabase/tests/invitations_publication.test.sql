\set ON_ERROR_STOP on

-- Use the second identity-test user, who owns workspace-two and is an editor there.
set role authenticated;
set request.jwt.claim.sub = '22222222-2222-4222-8222-222222222222';

do $$
declare
  v_workspace_id uuid;
  v_event_type_id uuid;
  v_template_id uuid;
  v_template_version_id uuid;
  v_invitation_id uuid;
  v_version_id uuid;
  v_publication_id uuid;
  v_count integer;
  v_status text;
begin
  select id into v_workspace_id from public.workspaces where slug = 'workspace-two';
  select id into v_event_type_id from public.event_types where code = 'wedding';
  select id into v_template_id from public.templates where code = 'test-wedding-template';
  select id into v_template_version_id from public.template_versions where template_id = v_template_id and version = 1;

  if v_workspace_id is null or v_template_id is null or v_template_version_id is null then
    raise exception 'Prerequisite workspace or published template missing';
  end if;

  insert into public.invitations (
    workspace_id, event_type_id, template_id, template_version_id, title, created_by
  ) values (
    v_workspace_id, v_event_type_id, v_template_id, v_template_version_id,
    'Pernikahan Contoh', auth.uid()
  ) returning id into v_invitation_id;

  -- Event type must match the selected template.
  begin
    insert into public.invitations (
      workspace_id, event_type_id, template_id, template_version_id, title, created_by
    )
    select v_workspace_id, et.id, v_template_id, v_template_version_id,
      'Wrong Event Type', auth.uid()
    from public.event_types et where et.code = 'birthday';
    raise exception 'Mismatched template event type was unexpectedly accepted';
  exception when check_violation then
    null;
  end;

  if not exists (
    select 1 from public.invitation_settings
    where invitation_id = v_invitation_id
      and rsvp_mode = 'public'
      and rsvp_enabled = false
  ) then
    raise exception 'Default invitation settings were not created';
  end if;

  -- Access-code hashes are intentionally not readable or writable by browser roles.
  begin
    perform rsvp_access_code_hash
    from public.invitation_settings
    where invitation_id = v_invitation_id;
    raise exception 'Authenticated user unexpectedly read the RSVP access-code hash';
  exception when insufficient_privilege then
    null;
  end;

  begin
    update public.invitation_settings
    set rsvp_access_code_hash = 'plaintext-must-not-be-stored'
    where invitation_id = v_invitation_id;
    raise exception 'Authenticated user unexpectedly wrote the RSVP access-code hash';
  exception when insufficient_privilege then
    null;
  end;

  insert into public.invitation_versions (
    invitation_id, version, content_json, change_summary, created_by
  ) values (
    v_invitation_id, 1,
    '{"hero":{"title":"Pernikahan Contoh"},"schedule":[]}'::jsonb,
    'Initial version',
    auth.uid()
  ) returning id into v_version_id;

  update public.invitations
  set current_version_id = v_version_id
  where id = v_invitation_id;

  insert into public.invitation_publications (
    invitation_id, invitation_version_id, published_by
  ) values (
    v_invitation_id, v_version_id, auth.uid()
  ) returning id into v_publication_id;

  select publication_status into v_status
  from public.invitations where id = v_invitation_id;

  if v_status <> 'published' then
    raise exception 'Publication trigger did not set invitation status to published';
  end if;

  perform public.change_invitation_slug(v_invitation_id, 'wedding-main');

  insert into public.slug_registry (
    slug, invitation_id, route_kind, redirect_to, created_by
  ) values (
    'wedding-old-alias', v_invitation_id, 'alias', 'wedding-main', auth.uid()
  );

  perform public.change_invitation_slug(v_invitation_id, 'wedding-main-new');

  if not exists (
    select 1 from public.slug_registry
    where slug = 'wedding-main-new'
      and invitation_id = v_invitation_id
      and route_kind = 'current'
      and redirect_to is null
  ) then
    raise exception 'New current slug was not created';
  end if;

  if (select count(*) from public.slug_registry
      where invitation_id = v_invitation_id
        and route_kind = 'alias'
        and redirect_to = 'wedding-main-new') <> 2 then
    raise exception 'Existing aliases were not rewritten directly to the latest current slug';
  end if;

  -- Slugs are globally unique, including the current route.
  begin
    insert into public.slug_registry (slug, invitation_id, route_kind, created_by)
    values ('wedding-main-new', v_invitation_id, 'current', auth.uid());
    raise exception 'Duplicate slug was unexpectedly accepted';
  exception when unique_violation then
    null;
  end;

  -- A slug alias cannot point to another alias.
  begin
    insert into public.slug_registry (
      slug, invitation_id, route_kind, redirect_to, created_by
    ) values (
      'wedding-alias-chain', v_invitation_id, 'alias', 'wedding-old-alias', auth.uid()
    );
    raise exception 'Alias chain was unexpectedly accepted';
  exception when check_violation then
    null;
  end;

  -- Viewer can read the invitation but cannot create another one.
  insert into public.workspace_members (workspace_id, user_id, role)
  values (v_workspace_id, '33333333-3333-4333-8333-333333333333', 'viewer');

  select count(*) into v_count
  from public.invitations where id = v_invitation_id;

  if v_count <> 1 then
    raise exception 'Workspace owner cannot read its invitation';
  end if;

  -- Unpublish is a one-way update to the publication record; slug remains reserved.
  update public.invitation_publications
  set is_current = false, unpublished_at = now()
  where id = v_publication_id;

  select publication_status into v_status
  from public.invitations where id = v_invitation_id;

  if v_status <> 'unpublished' then
    raise exception 'Unpublish trigger did not update invitation status';
  end if;

  if not exists (
    select 1 from public.slug_registry
    where slug = 'wedding-main-new' and route_kind = 'current'
  ) then
    raise exception 'Unpublishing released the current slug reservation';
  end if;
end
$$;

-- Published invitation versions cannot be edited or deleted, even by an elevated role.
reset role;
do $$
declare
  v_version_id uuid;
  rejected boolean := false;
begin
  select iv.id into v_version_id
  from public.invitation_versions iv
  join public.invitations i on i.id = iv.invitation_id
  where i.title = 'Pernikahan Contoh';

  begin
    update public.invitation_versions
    set content_json = '{"changed":true}'::jsonb
    where id = v_version_id;
  exception when object_not_in_prerequisite_state then
    rejected := true;
  end;

  if not rejected then
    raise exception 'Invitation version mutation was not blocked';
  end if;
end
$$;

-- User 3 is a viewer: read is allowed, insert is denied.
set role authenticated;
set request.jwt.claim.sub = '33333333-3333-4333-8333-333333333333';

do $$
declare
  visible_count integer;
  rejected boolean := false;
  v_workspace_id uuid;
  v_event_type_id uuid;
  v_template_id uuid;
  v_template_version_id uuid;
begin
  select count(*) into visible_count from public.invitations;
  if visible_count <> 1 then
    raise exception 'Viewer should read the workspace invitation; saw %', visible_count;
  end if;

  select id into v_workspace_id from public.workspaces where slug = 'workspace-two';
  select id into v_event_type_id from public.event_types where code = 'wedding';
  select id into v_template_id from public.templates where code = 'test-wedding-template';
  select id into v_template_version_id from public.template_versions where template_id = v_template_id and version = 1;

  begin
    insert into public.invitations (
      workspace_id, event_type_id, template_id, template_version_id, title, created_by
    ) values (
      v_workspace_id, v_event_type_id, v_template_id, v_template_version_id,
      'Viewer Must Not Create', auth.uid()
    );
  exception when insufficient_privilege then
    rejected := true;
  end;

  if not rejected then
    raise exception 'Viewer unexpectedly created an invitation';
  end if;
end
$$;

-- User 1 is not a member of workspace-two and must not see its invitation.
set request.jwt.claim.sub = '11111111-1111-4111-8111-111111111111';

do $$
declare
  visible_count integer;
begin
  select count(*) into visible_count from public.invitations;
  if visible_count <> 0 then
    raise exception 'RLS leaked an invitation from another workspace';
  end if;
end
$$;

reset role;

-- Anonymous role has no direct access to private invitation tables.
set role anon;
do $$
declare
  rejected boolean := false;
begin
  begin
    perform count(*) from public.invitations;
  exception when insufficient_privilege then
    rejected := true;
  end;

  if not rejected then
    raise exception 'Anonymous role unexpectedly read invitations';
  end if;
end
$$;
reset role;

select 'invitation_publication tests passed' as result;
