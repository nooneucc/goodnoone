-- GOODNOONE migration: invitations, immutable snapshots, publication history, and slug registry
-- Reviewed and tested on disposable PostgreSQL 17 before applying to Supabase.

alter table public.templates
  add constraint templates_id_event_type_key unique (id, event_type_id);

create table public.invitations (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces (id) on delete restrict,
  event_type_id uuid not null,
  template_id uuid not null,
  template_version_id uuid not null,
  current_version_id uuid,
  title text not null,
  publication_status text not null default 'draft',
  event_status text not null default 'upcoming',
  event_starts_at timestamptz,
  event_ends_at timestamptz,
  timezone text not null default 'Asia/Jakarta',
  created_by uuid references auth.users (id) on delete set null,
  deleted_at timestamptz,
  purge_after timestamptz,
  archived_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint invitations_title_length check (char_length(btrim(title)) between 2 and 160),
  constraint invitations_publication_status_check check (
    publication_status in ('draft', 'ready', 'published', 'unpublished', 'archived')
  ),
  constraint invitations_event_status_check check (
    event_status in ('upcoming', 'ongoing', 'completed', 'cancelled')
  ),
  constraint invitations_timezone_length check (char_length(btrim(timezone)) between 3 and 80),
  constraint invitations_event_time_order check (
    event_starts_at is null or event_ends_at is null or event_ends_at > event_starts_at
  ),
  constraint invitations_soft_delete_consistency check (
    (deleted_at is null and purge_after is null)
    or (
      deleted_at is not null
      and purge_after is not null
      and purge_after >= deleted_at
      and purge_after <= deleted_at + interval '30 days'
    )
  ),
  constraint invitations_template_event_type_fk
    foreign key (template_id, event_type_id)
    references public.templates (id, event_type_id)
    on delete restrict,
  constraint invitations_template_version_fk
    foreign key (template_id, template_version_id)
    references public.template_versions (template_id, id)
    on delete restrict
);

create table public.invitation_versions (
  id uuid primary key default gen_random_uuid(),
  invitation_id uuid not null references public.invitations (id) on delete restrict,
  version integer not null,
  content_json jsonb not null,
  change_summary text,
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  constraint invitation_versions_invitation_version_key unique (invitation_id, version),
  constraint invitation_versions_invitation_id_key unique (invitation_id, id),
  constraint invitation_versions_version_positive check (version > 0),
  constraint invitation_versions_content_object check (jsonb_typeof(content_json) = 'object'),
  constraint invitation_versions_change_summary_length check (
    change_summary is null or char_length(change_summary) <= 500
  )
);

alter table public.invitations
  add constraint invitations_current_version_fk
  foreign key (id, current_version_id)
  references public.invitation_versions (invitation_id, id)
  deferrable initially deferred;

create table public.invitation_publications (
  id uuid primary key default gen_random_uuid(),
  invitation_id uuid not null references public.invitations (id) on delete restrict,
  invitation_version_id uuid not null,
  published_at timestamptz not null default now(),
  unpublished_at timestamptz,
  published_by uuid references auth.users (id) on delete set null,
  is_current boolean not null default true,
  created_at timestamptz not null default now(),
  constraint invitation_publications_invitation_id_key unique (invitation_id, id),
  constraint invitation_publications_version_fk
    foreign key (invitation_id, invitation_version_id)
    references public.invitation_versions (invitation_id, id)
    on delete restrict,
  constraint invitation_publications_current_consistency check (
    (is_current and unpublished_at is null)
    or (not is_current and unpublished_at is not null)
  ),
  constraint invitation_publications_time_order check (
    unpublished_at is null or unpublished_at >= published_at
  )
);

create unique index invitation_publications_one_current_uidx
  on public.invitation_publications (invitation_id) where is_current;

create table public.slug_registry (
  slug text primary key,
  invitation_id uuid not null references public.invitations (id) on delete restrict,
  route_kind text not null,
  redirect_to text,
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  constraint slug_registry_slug_invitation_key unique (slug, invitation_id),
  constraint slug_registry_slug_format check (
    slug = lower(slug) and slug ~ '^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$'
  ),
  constraint slug_registry_route_kind_check check (route_kind in ('current', 'alias')),
  constraint slug_registry_route_target_check check (
    (route_kind = 'current' and redirect_to is null)
    or (route_kind = 'alias' and redirect_to is not null and redirect_to <> slug)
  ),
  constraint slug_registry_redirect_fk
    foreign key (redirect_to, invitation_id)
    references public.slug_registry (slug, invitation_id)
    deferrable initially deferred
);

create unique index slug_registry_one_current_per_invitation_uidx
  on public.slug_registry (invitation_id) where route_kind = 'current';

create index invitations_workspace_created_idx
  on public.invitations (workspace_id, created_at desc);

create index invitations_status_event_idx
  on public.invitations (publication_status, event_status);

create index invitation_versions_invitation_version_desc_idx
  on public.invitation_versions (invitation_id, version desc);

create index invitation_publications_invitation_published_idx
  on public.invitation_publications (invitation_id, published_at desc);

create index slug_registry_invitation_kind_idx
  on public.slug_registry (invitation_id, route_kind);

create table public.invitation_settings (
  invitation_id uuid primary key references public.invitations (id) on delete restrict,
  rsvp_enabled boolean not null default false,
  rsvp_mode text not null default 'public',
  rsvp_access_code_hash text,
  public_fields_json jsonb not null default '{}'::jsonb,
  settings_json jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  constraint invitation_settings_rsvp_mode_check check (
    rsvp_mode in ('public', 'guest_list', 'access_code')
  ),
  constraint invitation_settings_access_code_consistency check (
    (rsvp_mode = 'access_code' and rsvp_access_code_hash is not null)
    or (rsvp_mode <> 'access_code' and rsvp_access_code_hash is null)
  ),
  constraint invitation_settings_public_fields_object check (
    jsonb_typeof(public_fields_json) = 'object'
  ),
  constraint invitation_settings_settings_object check (
    jsonb_typeof(settings_json) = 'object'
  )
);

alter table public.invitations enable row level security;
alter table public.invitation_versions enable row level security;
alter table public.invitation_publications enable row level security;
alter table public.slug_registry enable row level security;
alter table public.invitation_settings enable row level security;

revoke all on public.invitations, public.invitation_versions,
  public.invitation_publications, public.slug_registry, public.invitation_settings
  from anon, authenticated;

grant select, insert on public.invitations to authenticated;
grant update (title, current_version_id, event_starts_at, event_ends_at, timezone,
  deleted_at, purge_after, updated_at) on public.invitations to authenticated;

grant select, insert on public.invitation_versions to authenticated;
grant select, insert on public.invitation_publications to authenticated;
grant update (is_current, unpublished_at) on public.invitation_publications to authenticated;
grant select, insert on public.slug_registry to authenticated;
grant update (slug) on public.slug_registry to authenticated;
grant select (invitation_id, rsvp_enabled, rsvp_mode, public_fields_json, settings_json, updated_at)
  on public.invitation_settings to authenticated;
grant insert (invitation_id, rsvp_enabled, rsvp_mode, public_fields_json, settings_json, updated_at)
  on public.invitation_settings to authenticated;
grant update (rsvp_enabled, rsvp_mode, public_fields_json, settings_json, updated_at)
  on public.invitation_settings to authenticated;

grant all on public.invitations, public.invitation_versions,
  public.invitation_publications, public.slug_registry, public.invitation_settings
  to service_role;

create policy invitations_select_workspace_member on public.invitations
  for select to authenticated using (
    exists (
      select 1 from public.workspace_members wm
      where wm.workspace_id = invitations.workspace_id
        and wm.user_id = (select auth.uid())
    )
  );

create policy invitations_insert_workspace_editor on public.invitations
  for insert to authenticated with check (
    publication_status = 'draft'
    and current_version_id is null
    and created_by = (select auth.uid())
    and exists (
      select 1 from public.workspace_members wm
      where wm.workspace_id = invitations.workspace_id
        and wm.user_id = (select auth.uid())
        and wm.role in ('admin', 'editor')
    )
  );

create policy invitations_update_workspace_editor on public.invitations
  for update to authenticated
  using (
    exists (
      select 1 from public.workspace_members wm
      where wm.workspace_id = invitations.workspace_id
        and wm.user_id = (select auth.uid())
        and wm.role in ('admin', 'editor')
    )
  )
  with check (
    exists (
      select 1 from public.workspace_members wm
      where wm.workspace_id = invitations.workspace_id
        and wm.user_id = (select auth.uid())
        and wm.role in ('admin', 'editor')
    )
  );

create policy invitation_versions_select_workspace_member on public.invitation_versions
  for select to authenticated using (
    exists (
      select 1
      from public.invitations i
      join public.workspace_members wm on wm.workspace_id = i.workspace_id
      where i.id = invitation_versions.invitation_id
        and wm.user_id = (select auth.uid())
    )
  );

create policy invitation_versions_insert_workspace_editor on public.invitation_versions
  for insert to authenticated with check (
    created_by = (select auth.uid())
    and exists (
      select 1
      from public.invitations i
      join public.workspace_members wm on wm.workspace_id = i.workspace_id
      where i.id = invitation_versions.invitation_id
        and wm.user_id = (select auth.uid())
        and wm.role in ('admin', 'editor')
    )
  );

create policy invitation_publications_select_workspace_member on public.invitation_publications
  for select to authenticated using (
    exists (
      select 1
      from public.invitations i
      join public.workspace_members wm on wm.workspace_id = i.workspace_id
      where i.id = invitation_publications.invitation_id
        and wm.user_id = (select auth.uid())
    )
  );

create policy invitation_publications_insert_workspace_editor on public.invitation_publications
  for insert to authenticated with check (
    is_current and unpublished_at is null
    and published_by = (select auth.uid())
    and exists (
      select 1
      from public.invitations i
      join public.workspace_members wm on wm.workspace_id = i.workspace_id
      where i.id = invitation_publications.invitation_id
        and wm.user_id = (select auth.uid())
        and wm.role in ('admin', 'editor')
    )
  );

create policy invitation_publications_unpublish_workspace_editor on public.invitation_publications
  for update to authenticated
  using (
    is_current
    and exists (
      select 1
      from public.invitations i
      join public.workspace_members wm on wm.workspace_id = i.workspace_id
      where i.id = invitation_publications.invitation_id
        and wm.user_id = (select auth.uid())
        and wm.role in ('admin', 'editor')
    )
  )
  with check (
    not is_current and unpublished_at is not null
    and exists (
      select 1
      from public.invitations i
      join public.workspace_members wm on wm.workspace_id = i.workspace_id
      where i.id = invitation_publications.invitation_id
        and wm.user_id = (select auth.uid())
        and wm.role in ('admin', 'editor')
    )
  );

create policy slug_registry_select_workspace_member on public.slug_registry
  for select to authenticated using (
    exists (
      select 1
      from public.invitations i
      join public.workspace_members wm on wm.workspace_id = i.workspace_id
      where i.id = slug_registry.invitation_id
        and wm.user_id = (select auth.uid())
    )
  );

create policy slug_registry_insert_workspace_editor on public.slug_registry
  for insert to authenticated with check (
    created_by = (select auth.uid())
    and exists (
      select 1
      from public.invitations i
      join public.workspace_members wm on wm.workspace_id = i.workspace_id
      where i.id = slug_registry.invitation_id
        and i.publication_status = 'published'
        and wm.user_id = (select auth.uid())
        and wm.role in ('admin', 'editor')
    )
  );

create policy slug_registry_update_workspace_editor on public.slug_registry
  for update to authenticated
  using (
    exists (
      select 1
      from public.invitations i
      join public.workspace_members wm on wm.workspace_id = i.workspace_id
      where i.id = slug_registry.invitation_id
        and i.publication_status = 'published'
        and wm.user_id = (select auth.uid())
        and wm.role in ('admin', 'editor')
    )
  )
  with check (
    exists (
      select 1
      from public.invitations i
      join public.workspace_members wm on wm.workspace_id = i.workspace_id
      where i.id = slug_registry.invitation_id
        and i.publication_status = 'published'
        and wm.user_id = (select auth.uid())
        and wm.role in ('admin', 'editor')
    )
  );

create policy invitation_settings_select_workspace_member on public.invitation_settings
  for select to authenticated using (
    exists (
      select 1
      from public.invitations i
      join public.workspace_members wm on wm.workspace_id = i.workspace_id
      where i.id = invitation_settings.invitation_id
        and wm.user_id = (select auth.uid())
    )
  );

create policy invitation_settings_insert_workspace_editor on public.invitation_settings
  for insert to authenticated with check (
    exists (
      select 1
      from public.invitations i
      join public.workspace_members wm on wm.workspace_id = i.workspace_id
      where i.id = invitation_settings.invitation_id
        and wm.user_id = (select auth.uid())
        and wm.role in ('admin', 'editor')
    )
  );

create policy invitation_settings_update_workspace_editor on public.invitation_settings
  for update to authenticated
  using (
    exists (
      select 1
      from public.invitations i
      join public.workspace_members wm on wm.workspace_id = i.workspace_id
      where i.id = invitation_settings.invitation_id
        and wm.user_id = (select auth.uid())
        and wm.role in ('admin', 'editor')
    )
  )
  with check (
    exists (
      select 1
      from public.invitations i
      join public.workspace_members wm on wm.workspace_id = i.workspace_id
      where i.id = invitation_settings.invitation_id
        and wm.user_id = (select auth.uid())
        and wm.role in ('admin', 'editor')
    )
  );

create or replace function private.validate_invitation_template_version()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_template_status text;
  v_template_event_type_id uuid;
  v_published_at timestamptz;
begin
  select t.status, t.event_type_id, tv.published_at
    into v_template_status, v_template_event_type_id, v_published_at
  from public.templates t
  join public.template_versions tv
    on tv.template_id = t.id
   and tv.id = new.template_version_id
  where t.id = new.template_id;

  if not found
    or v_template_event_type_id is distinct from new.event_type_id
    or v_template_status <> 'active'
    or v_published_at is null then
    raise exception 'Invitation must use a published version of an active template for the selected event type'
      using errcode = '23514';
  end if;

  return new;
end;
$$;

create trigger invitations_require_active_published_template
  before insert or update of event_type_id, template_id, template_version_id
  on public.invitations
  for each row execute function private.validate_invitation_template_version();

create or replace function private.create_default_invitation_settings()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  insert into public.invitation_settings (invitation_id)
  values (new.id);
  return new;
end;
$$;

create trigger invitations_create_default_settings
  after insert on public.invitations
  for each row execute function private.create_default_invitation_settings();

-- Preserve published template immutability while allowing FK creator attribution cleanup.
create or replace function private.prevent_published_template_version_mutation()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    if old.published_at is not null then
      raise exception 'Published template versions cannot be deleted'
        using errcode = '55000';
    end if;
    return old;
  end if;

  if old.published_at is not null then
    if old.created_by is not null
      and new.created_by is null
      and new.id = old.id
      and new.template_id = old.template_id
      and new.version = old.version
      and new.schema_json = old.schema_json
      and new.default_data_json = old.default_data_json
      and new.theme_json = old.theme_json
      and new.validation_json = old.validation_json
      and new.published_at = old.published_at
      and new.created_at = old.created_at then
      return new;
    end if;

    raise exception 'Published template versions are immutable; create a new version'
      using errcode = '55000';
  end if;

  return new;
end;
$$;

create or replace function private.prevent_invitation_version_mutation()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  -- Permit only the FK's ON DELETE SET NULL cleanup for creator attribution.
  if tg_op = 'UPDATE'
    and old.created_by is not null
    and new.created_by is null
    and new.id = old.id
    and new.invitation_id = old.invitation_id
    and new.version = old.version
    and new.content_json = old.content_json
    and new.change_summary is not distinct from old.change_summary
    and new.created_at = old.created_at then
    return new;
  end if;

  raise exception 'Invitation versions are immutable; create a new version'
    using errcode = '55000';
end;
$$;

create trigger invitation_versions_immutable
  before update or delete on public.invitation_versions
  for each row execute function private.prevent_invitation_version_mutation();

create or replace function private.prevent_publication_history_mutation()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  -- Permit the FK's ON DELETE SET NULL cleanup for publisher attribution.
  if old.published_by is not null
    and new.published_by is null
    and new.id = old.id
    and new.invitation_id = old.invitation_id
    and new.invitation_version_id = old.invitation_version_id
    and new.published_at = old.published_at
    and new.unpublished_at is not distinct from old.unpublished_at
    and new.is_current = old.is_current
    and new.created_at = old.created_at then
    return new;
  end if;

  if old.is_current
    and not new.is_current
    and old.unpublished_at is null
    and new.unpublished_at is not null
    and new.invitation_id = old.invitation_id
    and new.invitation_version_id = old.invitation_version_id
    and new.published_at = old.published_at
    and new.published_by is not distinct from old.published_by
    and new.created_at = old.created_at then
    return new;
  end if;

  raise exception 'Publication history is immutable except for one unpublish transition'
    using errcode = '55000';
end;
$$;

create trigger invitation_publications_history_immutable
  before update on public.invitation_publications
  for each row execute function private.prevent_publication_history_mutation();

create or replace function private.sync_invitation_publication_status()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_invitation_id uuid := new.invitation_id;
begin
  if auth.uid() is null or not exists (
    select 1
    from public.invitations i
    join public.workspace_members wm on wm.workspace_id = i.workspace_id
    where i.id = v_invitation_id
      and wm.user_id = auth.uid()
      and wm.role in ('admin', 'editor')
  ) then
    raise exception 'Invitation editor authorization required'
      using errcode = '42501';
  end if;

  if exists (
    select 1 from public.invitation_publications p
    where p.invitation_id = v_invitation_id and p.is_current
  ) then
    update public.invitations
    set publication_status = 'published', updated_at = now()
    where id = v_invitation_id and publication_status <> 'archived';
  else
    update public.invitations
    set publication_status = 'unpublished', updated_at = now()
    where id = v_invitation_id and publication_status <> 'archived';
  end if;

  return new;
end;
$$;

create trigger invitation_publications_sync_status
  after insert or update of is_current, unpublished_at on public.invitation_publications
  for each row execute function private.sync_invitation_publication_status();

drop trigger if exists slug_alias_target_must_be_current on public.slug_registry;

create or replace function private.validate_slug_alias_target()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_target_kind text;
begin
  if new.route_kind = 'alias' then
    select sr.route_kind into v_target_kind
    from public.slug_registry sr
    where sr.slug = new.redirect_to
      and sr.invitation_id = new.invitation_id;

    if v_target_kind is distinct from 'current' then
      raise exception 'Slug aliases must point directly to the current slug of the same invitation'
        using errcode = '23514';
    end if;
  end if;

  return new;
end;
$$;

create trigger slug_alias_target_must_be_current
  before insert or update on public.slug_registry
  for each row execute function private.validate_slug_alias_target();

create or replace function private.prevent_slug_alias_rename()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if old.route_kind = 'alias'
    and (new.slug is distinct from old.slug or new.route_kind is distinct from old.route_kind) then
    raise exception 'Slug aliases are permanent and cannot be renamed or converted'
      using errcode = '55000';
  end if;
  return new;
end;
$$;

create trigger slug_aliases_are_permanent
  before update of slug, route_kind on public.slug_registry
  for each row execute function private.prevent_slug_alias_rename();

-- When a current slug changes, preserve the old slug as an alias and retarget all aliases.
create or replace function private.preserve_slug_aliases()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_workspace_id uuid;
  v_publication_status text;
begin
  if old.route_kind <> 'current' or new.route_kind <> 'current' or old.slug = new.slug then
    return new;
  end if;

  if auth.uid() is null then
    raise exception 'Authentication required to change a slug'
      using errcode = '42501';
  end if;

  select i.workspace_id, i.publication_status
    into v_workspace_id, v_publication_status
  from public.invitations i
  where i.id = new.invitation_id;

  if not found or v_publication_status <> 'published'
    or not exists (
      select 1 from public.workspace_members wm
      where wm.workspace_id = v_workspace_id
        and wm.user_id = auth.uid()
        and wm.role in ('admin', 'editor')
    ) then
    raise exception 'Published invitation editor authorization required'
      using errcode = '42501';
  end if;

  insert into public.slug_registry (slug, invitation_id, route_kind, redirect_to, created_by)
  values (old.slug, new.invitation_id, 'alias', new.slug, auth.uid());

  update public.slug_registry
  set redirect_to = new.slug
  where invitation_id = new.invitation_id
    and route_kind = 'alias'
    and slug <> old.slug;

  return new;
end;
$$;

create trigger current_slug_change_preserves_aliases
  after update of slug on public.slug_registry
  for each row execute function private.preserve_slug_aliases();

create or replace function public.change_invitation_slug(
  p_invitation_id uuid,
  p_new_slug text
)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_workspace_id uuid;
  v_publication_status text;
  v_current_slug text;
begin
  if auth.uid() is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  if p_new_slug is null
    or p_new_slug <> lower(p_new_slug)
    or p_new_slug !~ '^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]

revoke all on function private.validate_invitation_template_version() from public, anon, authenticated;
revoke all on function private.create_default_invitation_settings() from public, anon, authenticated;
revoke all on function private.prevent_invitation_version_mutation() from public, anon, authenticated;
revoke all on function private.prevent_publication_history_mutation() from public, anon, authenticated;
revoke all on function private.sync_invitation_publication_status() from public, anon, authenticated;
revoke all on function private.validate_slug_alias_target() from public, anon, authenticated;
revoke all on function private.prevent_slug_alias_rename() from public, anon, authenticated;
revoke all on function private.preserve_slug_aliases() from public, anon, authenticated;

revoke all on function public.change_invitation_slug(uuid, text) from public, anon;
grant execute on function public.change_invitation_slug(uuid, text) to authenticated;

comment on table public.invitations is 'Workspace-scoped invitation draft and lifecycle record. Public content is served through a safe server projection.';
comment on table public.invitation_versions is 'Immutable invitation content snapshots. Every save creates a new version.';
comment on table public.invitation_publications is 'Publication history referencing an exact immutable invitation version.';
comment on table public.slug_registry is 'Global unique current slugs and permanent aliases. Alias targets always point directly to the current slug.';
comment on table public.invitation_settings is 'Private RSVP and public-field configuration. Access codes are stored as hashes only.';
comment on function public.change_invitation_slug(uuid, text) is 'Atomically reserves a new current slug and rewrites every alias to point directly to it.';
 then
    raise exception 'Slug must be 3-63 lowercase letters, numbers, or hyphens'
      using errcode = '22023';
  end if;

  select i.workspace_id, i.publication_status
    into v_workspace_id, v_publication_status
  from public.invitations i
  where i.id = p_invitation_id;

  if not found or v_publication_status <> 'published' then
    raise exception 'Only published invitations can reserve or change a slug'
      using errcode = '42501';
  end if;

  if not exists (
    select 1 from public.workspace_members wm
    where wm.workspace_id = v_workspace_id
      and wm.user_id = auth.uid()
      and wm.role in ('admin', 'editor')
  ) then
    raise exception 'Workspace editor permission required'
      using errcode = '42501';
  end if;

  select sr.slug into v_current_slug
  from public.slug_registry sr
  where sr.invitation_id = p_invitation_id
    and sr.route_kind = 'current';

  if v_current_slug = p_new_slug then
    return;
  end if;

  if v_current_slug is null then
    insert into public.slug_registry (slug, invitation_id, route_kind, created_by)
    values (p_new_slug, p_invitation_id, 'current', auth.uid());
  else
    update public.slug_registry
    set slug = p_new_slug
    where slug = v_current_slug
      and invitation_id = p_invitation_id
      and route_kind = 'current';
  end if;
end;
$$;

revoke all on function private.validate_invitation_template_version() from public, anon, authenticated;
revoke all on function private.create_default_invitation_settings() from public, anon, authenticated;
revoke all on function private.prevent_invitation_version_mutation() from public, anon, authenticated;
revoke all on function private.prevent_publication_history_mutation() from public, anon, authenticated;
revoke all on function private.sync_invitation_publication_status() from public, anon, authenticated;
revoke all on function private.validate_slug_alias_target() from public, anon, authenticated;

revoke all on function public.change_invitation_slug(uuid, text) from public, anon;
grant execute on function public.change_invitation_slug(uuid, text) to authenticated;

comment on table public.invitations is 'Workspace-scoped invitation draft and lifecycle record. Public content is served through a safe server projection.';
comment on table public.invitation_versions is 'Immutable invitation content snapshots. Every save creates a new version.';
comment on table public.invitation_publications is 'Publication history referencing an exact immutable invitation version.';
comment on table public.slug_registry is 'Global unique current slugs and permanent aliases. Alias targets always point directly to the current slug.';
comment on table public.invitation_settings is 'Private RSVP and public-field configuration. Access codes are stored as hashes only.';
comment on function public.change_invitation_slug(uuid, text) is 'Atomically reserves a new current slug and rewrites every alias to point directly to it.';
