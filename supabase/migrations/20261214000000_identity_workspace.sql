-- GOODNOONE migration 001: identity and workspace foundation
-- Prepared for review only. Not applied to Supabase.
-- Ownership is authoritative in workspaces.owner_user_id.
-- A deferred composite FK guarantees the owner remains a workspace member.

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text,
  avatar_path text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_display_name_length check (display_name is null or char_length(display_name) between 1 and 120)
);

create table public.workspaces (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  slug text not null,
  owner_user_id uuid not null references auth.users (id) on delete restrict,
  is_default boolean not null default false,
  deleted_at timestamptz,
  purge_after timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint workspaces_name_length check (char_length(btrim(name)) between 1 and 120),
  constraint workspaces_slug_format check (slug = lower(slug) and slug ~ '^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$'),
  constraint workspaces_slug_key unique (slug),
  constraint workspaces_id_owner_key unique (id, owner_user_id),
  constraint workspaces_soft_delete_consistency check (
    (deleted_at is null and purge_after is null)
    or (deleted_at is not null and purge_after is not null and purge_after >= deleted_at)
  )
);

create unique index workspaces_one_default_per_owner_uidx
  on public.workspaces (owner_user_id) where is_default;

create table public.workspace_members (
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  role text not null default 'editor',
  created_at timestamptz not null default now(),
  constraint workspace_members_pkey primary key (workspace_id, user_id),
  constraint workspace_members_role_check check (role in ('admin', 'editor', 'viewer'))
);

create index workspace_members_user_id_idx on public.workspace_members (user_id, workspace_id);

alter table public.workspaces
  add constraint workspaces_owner_must_be_member_fk
  foreign key (id, owner_user_id)
  references public.workspace_members (workspace_id, user_id)
  on delete no action deferrable initially deferred;

alter table public.profiles enable row level security;
alter table public.workspaces enable row level security;
alter table public.workspace_members enable row level security;

revoke all on public.profiles, public.workspaces, public.workspace_members from anon, authenticated;
grant select, insert, update on public.profiles to authenticated;
grant select, insert, update on public.workspaces to authenticated;
grant select, insert, update, delete on public.workspace_members to authenticated;

create policy profiles_select_self on public.profiles
  for select to authenticated using (id = (select auth.uid()));
create policy profiles_insert_self on public.profiles
  for insert to authenticated with check (id = (select auth.uid()));
create policy profiles_update_self on public.profiles
  for update to authenticated using (id = (select auth.uid())) with check (id = (select auth.uid()));

create policy workspaces_select_member_or_owner on public.workspaces
  for select to authenticated using (
    owner_user_id = (select auth.uid())
    or exists (
      select 1 from public.workspace_members wm
      where wm.workspace_id = workspaces.id and wm.user_id = (select auth.uid())
    )
  );

create policy workspaces_insert_self_owned on public.workspaces
  for insert to authenticated with check (owner_user_id = (select auth.uid()));

create policy workspaces_update_owner on public.workspaces
  for update to authenticated
  using (owner_user_id = (select auth.uid()))
  with check (
    exists (
      select 1 from public.workspace_members wm
      where wm.workspace_id = workspaces.id and wm.user_id = (select auth.uid())
    )
  );

-- Self-only visibility avoids recursive RLS. A member-directory read path for
-- workspace admins will be added as a separately reviewed server/RPC contract.
create policy workspace_members_select_self on public.workspace_members
  for select to authenticated using (user_id = (select auth.uid()));

create policy workspace_members_insert_owner_or_admin on public.workspace_members
  for insert to authenticated with check (
    exists (
      select 1 from public.workspaces w
      where w.id = workspace_members.workspace_id and w.owner_user_id = (select auth.uid())
    )
    or exists (
      select 1 from public.workspace_members actor
      where actor.workspace_id = workspace_members.workspace_id
        and actor.user_id = (select auth.uid()) and actor.role = 'admin'
    )
  );

create policy workspace_members_update_admin on public.workspace_members
  for update to authenticated
  using (
    exists (
      select 1 from public.workspace_members actor
      where actor.workspace_id = workspace_members.workspace_id
        and actor.user_id = (select auth.uid()) and actor.role = 'admin'
    )
    or exists (
      select 1 from public.workspaces w
      where w.id = workspace_members.workspace_id and w.owner_user_id = (select auth.uid())
    )
  )
  with check (
    exists (
      select 1 from public.workspace_members actor
      where actor.workspace_id = workspace_members.workspace_id
        and actor.user_id = (select auth.uid()) and actor.role = 'admin'
    )
    or exists (
      select 1 from public.workspaces w
      where w.id = workspace_members.workspace_id and w.owner_user_id = (select auth.uid())
    )
  );

create policy workspace_members_delete_admin on public.workspace_members
  for delete to authenticated using (
    exists (
      select 1 from public.workspace_members actor
      where actor.workspace_id = workspace_members.workspace_id
        and actor.user_id = (select auth.uid()) and actor.role = 'admin'
    )
    or exists (
      select 1 from public.workspaces w
      where w.id = workspace_members.workspace_id and w.owner_user_id = (select auth.uid())
    )
  );

create or replace function public.bootstrap_default_workspace(p_name text, p_slug text)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_workspace_id uuid;
  v_slug text := lower(btrim(p_slug));
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  if p_name is null or char_length(btrim(p_name)) not between 1 and 120 then
    raise exception 'Workspace name must be 1-120 characters' using errcode = '22023';
  end if;
  if v_slug is null or v_slug !~ '^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$' then
    raise exception 'Workspace slug format is invalid' using errcode = '22023';
  end if;

  insert into public.profiles (id) values (v_user_id) on conflict (id) do nothing;

  insert into public.workspaces (name, slug, owner_user_id, is_default)
  values (btrim(p_name), v_slug, v_user_id, true)
  on conflict (owner_user_id) where is_default do nothing
  returning id into v_workspace_id;

  if v_workspace_id is null then
    select w.id into v_workspace_id
    from public.workspaces w
    where w.owner_user_id = v_user_id and w.is_default = true;
  else
    insert into public.workspace_members (workspace_id, user_id, role)
    values (v_workspace_id, v_user_id, 'admin');
  end if;

  return v_workspace_id;
end;
$$;

create or replace function public.transfer_workspace_ownership(p_workspace_id uuid, p_new_owner_user_id uuid)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  if p_new_owner_user_id is null then
    raise exception 'New owner is required' using errcode = '22023';
  end if;

  update public.workspaces
  set owner_user_id = p_new_owner_user_id, updated_at = now()
  where id = p_workspace_id and owner_user_id = auth.uid();

  if not found then
    raise exception 'Workspace not found or caller is not its owner' using errcode = '42501';
  end if;
end;
$$;

revoke all on function public.bootstrap_default_workspace(text, text) from public, anon;
revoke all on function public.transfer_workspace_ownership(uuid, uuid) from public, anon;
grant execute on function public.bootstrap_default_workspace(text, text) to authenticated;
grant execute on function public.transfer_workspace_ownership(uuid, uuid) to authenticated;

comment on table public.profiles is 'Application profile linked one-to-one with auth.users.';
comment on table public.workspaces is 'Tenant boundary. owner_user_id is the authoritative owner identity.';
comment on table public.workspace_members is 'Workspace membership. Owner identity is stored in workspaces.owner_user_id.';
comment on function public.bootstrap_default_workspace(text, text) is 'Idempotently creates the caller profile and default workspace.';
comment on function public.transfer_workspace_ownership(uuid, uuid) is 'Transfers ownership to an existing workspace member in one transaction.';
