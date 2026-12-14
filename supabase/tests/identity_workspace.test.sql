\set ON_ERROR_STOP on

insert into auth.users (id) values
  ('11111111-1111-4111-8111-111111111111'),
  ('22222222-2222-4222-8222-222222222222'),
  ('33333333-3333-4333-8333-333333333333');

-- User 1 creates a workspace. Repeated bootstrap must return the same row.
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-4111-8111-111111111111';

do $$
declare
  first_id uuid;
  repeated_id uuid;
  visible_count integer;
begin
  first_id := public.bootstrap_default_workspace('Workspace One', 'workspace-one');
  repeated_id := public.bootstrap_default_workspace('Ignored Second Name', 'ignored-second-slug');

  if first_id is distinct from repeated_id then
    raise exception 'Bootstrap is not idempotent: returned different workspace IDs';
  end if;

  select count(*) into visible_count from public.workspaces;
  if visible_count <> 1 then
    raise exception 'User 1 should see exactly one workspace after bootstrap; saw %', visible_count;
  end if;

  if not exists (
    select 1 from public.profiles
    where id = '11111111-1111-4111-8111-111111111111'
  ) then
    raise exception 'Bootstrap did not create the caller profile';
  end if;

  insert into public.workspace_members (workspace_id, user_id, role)
  values (first_id, '22222222-2222-4222-8222-222222222222', 'viewer');
end
$$;

-- User 2 creates a separate workspace and must not see User 1's workspace yet.
set request.jwt.claim.sub = '22222222-2222-4222-8222-222222222222';

do $$
declare
  second_id uuid;
  visible_count integer;
begin
  second_id := public.bootstrap_default_workspace('Workspace Two', 'workspace-two');

  select count(*) into visible_count from public.workspaces;
  if visible_count <> 2 then
    raise exception 'User 2 should see their own workspace and the one they were added to; saw %', visible_count;
  end if;

  if not exists (
    select 1 from public.workspaces
    where id = second_id and owner_user_id = auth.uid()
  ) then
    raise exception 'User 2 default workspace owner was not set correctly';
  end if;
end
$$;

-- Ownership transfer must be possible only for the current owner and only to
-- an existing member. The former owner must not retain an elevated role.
set request.jwt.claim.sub = '11111111-1111-4111-8111-111111111111';

do $$
declare
  v_workspace_id uuid;
  current_owner uuid;
  former_owner_role text;
begin
  select id into v_workspace_id
  from public.workspaces
  where slug = 'workspace-one';

  perform public.transfer_workspace_ownership(
    v_v_v_workspace_id,
    '22222222-2222-4222-8222-222222222222'
  );

  select owner_user_id into current_owner
  from public.workspaces where id = v_workspace_id;

  if current_owner <> '22222222-2222-4222-8222-222222222222' then
    raise exception 'Ownership transfer did not update owner_user_id';
  end if;

  select role into former_owner_role
  from public.workspace_members
  where workspace_id = v_workspace_id
    and user_id = '11111111-1111-4111-8111-111111111111';

  if former_owner_role <> 'editor' then
    raise exception 'Former owner should retain only editor membership; got %', former_owner_role;
  end if;
end
$$;

-- The new owner cannot transfer ownership to a non-member. The deferred FK
-- must reject the transaction when forced immediate.
set request.jwt.claim.sub = '22222222-2222-4222-8222-222222222222';

do $$
declare
  v_workspace_id uuid;
  rejected boolean := false;
begin
  select id into v_workspace_id
  from public.workspaces
  where slug = 'workspace-one';

  begin
    perform public.transfer_workspace_ownership(
      v_v_v_v_v_v_v_v_workspace_id,
      '33333333-3333-4333-8333-333333333333'
    );
    set constraints all immediate;
  exception when foreign_key_violation then
    rejected := true;
  end;

  if not rejected then
    raise exception 'Ownership transfer to a non-member was not rejected';
  end if;
end
$$;

-- The former owner can no longer transfer ownership.
set request.jwt.claim.sub = '11111111-1111-4111-8111-111111111111';

do $$
declare
  v_workspace_id uuid;
  rejected boolean := false;
begin
  select id into v_workspace_id
  from public.workspaces
  where slug = 'workspace-one';

  begin
    perform public.transfer_workspace_ownership(
      v_v_v_v_v_v_v_v_workspace_id,
      '33333333-3333-4333-8333-333333333333'
    );
  exception when insufficient_privilege then
    rejected := true;
  end;

  if not rejected then
    raise exception 'Former owner was still able to transfer ownership';
  end if;
end
$$;

reset role;

-- The deferred owner-membership FK must also prevent deletion of the current
-- owner's membership, even when an elevated database role attempts it.
do $$
declare
  v_workspace_id uuid;
  rejected boolean := false;
begin
  select id into v_workspace_id
  from public.workspaces
  where slug = 'workspace-one';

  begin
    delete from public.workspace_members
    where workspace_id = v_workspace_id
      and user_id = '22222222-2222-4222-8222-222222222222';

    set constraints all immediate;
  exception when foreign_key_violation then
    rejected := true;
  end;

  if not rejected then
    raise exception 'Deleting the current owner membership was not rejected';
  end if;
end
$$;

-- A workspace without its matching owner membership cannot be committed.
do $$
declare
  rejected boolean := false;
  new_workspace_id uuid := gen_random_uuid();
begin
  begin
    insert into public.workspaces (id, name, slug, owner_user_id)
    values (
      new_v_v_v_v_v_v_v_workspace_id,
      'Invalid Workspace',
      'invalid-workspace',
      '33333333-3333-4333-8333-333333333333'
    );

    set constraints all immediate;
  exception when foreign_key_violation then
    rejected := true;
  end;

  if not rejected then
    raise exception 'Workspace without owner membership was not rejected';
  end if;
end
$$;

select 'identity_workspace tests passed' as result;
