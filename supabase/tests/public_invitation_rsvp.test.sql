\set ON_ERROR_STOP on

-- User 2 owns workspace-two and can publish the test invitation.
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
  v_version_number integer;
  v_content jsonb;
  v_publication_id uuid;
  v_count integer;
begin
  select id into v_workspace_id from public.workspaces where slug = 'workspace-two';
  select id into v_event_type_id from public.event_types where code = 'wedding';
  select id, current_version_id into v_template_id, v_template_version_id
  from public.templates where code = 'test-wedding-template' and status = 'active';

  select c.invitation_id, c.version_id, c.version_number
    into v_invitation_id, v_version_id, v_version_number
  from public.create_invitation_draft(
    v_workspace_id, v_event_type_id, v_template_id, v_template_version_id,
    'RSVP Test Invitation', null, null, 'Asia/Jakarta'
  ) c;

  update public.invitation_settings
  set rsvp_enabled = true, rsvp_mode = 'public'
  where invitation_id = v_invitation_id;

  select p.publication_id into v_publication_id
  from public.publish_invitation(v_invitation_id, 'rsvp-test-invitation') p;

  if v_publication_id is null then
    raise exception 'Publish RPC did not return a publication id';
  end if;

  if not exists (
    select 1 from public.invitations
    where id = v_invitation_id and publication_status = 'published'
  ) then
    raise exception 'Publish RPC did not transition invitation status';
  end if;

  if not exists (
    select 1 from public.slug_registry
    where invitation_id = v_invitation_id and slug = 'rsvp-test-invitation' and route_kind = 'current'
  ) then
    raise exception 'Publish RPC did not reserve the current slug';
  end if;

  -- Editing after publication creates a draft version but must not change the published snapshot.
  select content_json into v_content from public.invitation_versions where id = v_version_id;
  v_content := jsonb_set(v_content, '{hero,title}', '"Draft after publish"'::jsonb, true);
  select s.version_id, s.version_number into v_version_id, v_version_number
  from public.save_invitation_version(v_invitation_id, 1, v_content, 'Draft after publish') s;

  if v_version_number <> 2 then
    raise exception 'Post-publication draft version was not appended';
  end if;

  select count(*) into v_count
  from public.published_invitations
  where slug = 'rsvp-test-invitation'
    and route_kind = 'current'
    and content_json #>> '{hero,title}' is distinct from 'Draft after publish';

  if v_count <> 1 then
    raise exception 'Published projection did not preserve the immutable published version';
  end if;

  perform public.change_invitation_slug(v_invitation_id, 'rsvp-test-renamed');

  if not exists (
    select 1 from public.published_invitations
    where slug = 'rsvp-test-invitation'
      and route_kind = 'alias'
      and redirect_to = 'rsvp-test-renamed'
  ) then
    raise exception 'Published projection did not expose the old slug as a redirect alias';
  end if;
end
$$;

reset role;
set role anon;

do $$
declare
  v_rsvp_id uuid;
  v_invitation_id uuid;
  v_count integer;
  v_alias_rejected boolean := false;
  v_duplicate_rejected boolean := false;
  v_private_read_rejected boolean := false;
begin
  select count(*) into v_count
  from public.published_invitations
  where slug = 'rsvp-test-invitation'
    and route_kind = 'alias'
    and redirect_to = 'rsvp-test-renamed';

  if v_count <> 1 then
    raise exception 'Anonymous user cannot read the safe published alias projection';
  end if;

  select public.submit_invitation_rsvp(
    'rsvp-test-renamed', 'Guest One', 'guest@example.com', 'attending', 2, 'See you there'
  ) into v_rsvp_id;

  if v_rsvp_id is null then
    raise exception 'Public RSVP RPC did not return a response id';
  end if;

  -- Direct inserts are permitted only through the same published/current/RLS gate.
  select invitation_id into v_invitation_id
  from public.published_invitations
  where slug = 'rsvp-test-renamed' and route_kind = 'current';

  insert into public.invitation_rsvps (
    public_slug, invitation_id, guest_name, guest_email, attendance, guest_count
  ) values (
    'rsvp-test-renamed', v_invitation_id, 'Direct Guest', 'direct@example.com', 'attending', 1
  );

  begin
    insert into public.invitation_rsvps (
      public_slug, invitation_id, guest_name, guest_email, attendance, guest_count
    ) values (
      'rsvp-test-invitation', v_invitation_id, 'Alias Direct Guest', 'alias-direct@example.com', 'attending', 1
    );
  exception when insufficient_privilege then
    v_alias_rejected := true;
  end;

  if not v_alias_rejected then
    raise exception 'Anonymous direct insert through an alias slug was accepted';
  end if;

  begin
    perform public.submit_invitation_rsvp(
      'rsvp-test-renamed', 'Guest One', 'GUEST@example.com', 'attending', 2, null
    );
  exception when unique_violation then
    v_duplicate_rejected := true;
  end;

  if not v_duplicate_rejected then
    raise exception 'Duplicate RSVP for the same normalized email was accepted';
  end if;

  v_alias_rejected := false;
  begin
    perform public.submit_invitation_rsvp(
      'rsvp-test-invitation', 'Alias Guest', 'alias@example.com', 'attending', 1, null
    );
  exception when insufficient_privilege then
    v_alias_rejected := true;
  end;

  if not v_alias_rejected then
    raise exception 'RSVP submission through an alias slug was unexpectedly accepted';
  end if;

  begin
    perform count(*) from public.invitation_rsvps;
  exception when insufficient_privilege then
    v_private_read_rejected := true;
  end;

  if not v_private_read_rejected then
    raise exception 'Anonymous user unexpectedly read private RSVP records';
  end if;
end
$$;

reset role;
set role authenticated;
set request.jwt.claim.sub = '22222222-2222-4222-8222-222222222222';

do $$
declare
  v_invitation_id uuid;
  v_count integer;
begin
  select id into v_invitation_id from public.invitations where title = 'RSVP Test Invitation';
  perform public.unpublish_invitation(v_invitation_id);

  select count(*) into v_count
  from public.published_invitations
  where invitation_id = v_invitation_id;

  if v_count <> 0 then
    raise exception 'Unpublished invitation remained visible in the public projection';
  end if;

  if not exists (
    select 1 from public.slug_registry
    where invitation_id = v_invitation_id and slug = 'rsvp-test-renamed' and route_kind = 'current'
  ) then
    raise exception 'Unpublishing released the current slug reservation';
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
    perform public.submit_invitation_rsvp(
      'rsvp-test-renamed', 'Late Guest', 'late@example.com', 'attending', 1, null
    );
  exception when insufficient_privilege then
    rejected := true;
  end;

  if not rejected then
    raise exception 'RSVP was accepted after unpublishing';
  end if;
end
$$;
reset role;

do $$
declare
  v_security_definer boolean;
begin
  select prosecdef into v_security_definer
  from pg_proc
  where oid = 'public.submit_invitation_rsvp(text,text,text,text,integer,text)'::regprocedure;
  if v_security_definer then
    raise exception 'Public RSVP function must not run as SECURITY DEFINER';
  end if;
end
$$;

select 'public invitation and RSVP tests passed' as result;
