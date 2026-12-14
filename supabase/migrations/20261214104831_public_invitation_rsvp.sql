-- Public invitation projection, explicit publication lifecycle, and constrained RSVP intake.

create or replace function public.publish_invitation(
  p_invitation_id uuid,
  p_slug text
)
returns table (publication_id uuid, slug text)
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_workspace_id uuid;
  v_current_version_id uuid;
  v_deleted_at timestamptz;
  v_publication_status text;
  v_current_slug text;
  v_publication_id uuid;
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  if p_slug is null
    or p_slug <> lower(p_slug)
    or p_slug !~ '^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$' then
    raise exception 'Slug must be 3-63 lowercase letters, numbers, or hyphens'
      using errcode = '22023';
  end if;

  select i.workspace_id, i.current_version_id, i.deleted_at, i.publication_status
    into v_workspace_id, v_current_version_id, v_deleted_at, v_publication_status
  from public.invitations i
  where i.id = p_invitation_id
  for update;

  if not found or v_deleted_at is not null or v_publication_status = 'archived' then
    raise exception 'Invitation not found or cannot be published' using errcode = '42501';
  end if;

  if not exists (
    select 1 from public.workspace_members wm
    where wm.workspace_id = v_workspace_id
      and wm.user_id = v_user_id
      and wm.role in ('admin', 'editor')
  ) then
    raise exception 'Workspace editor permission required' using errcode = '42501';
  end if;

  if v_current_version_id is null or not exists (
    select 1 from public.invitation_versions iv
    where iv.id = v_current_version_id
      and iv.invitation_id = p_invitation_id
  ) then
    raise exception 'A valid current invitation version is required' using errcode = '23503';
  end if;

  select sr.slug into v_current_slug
  from public.slug_registry sr
  where sr.invitation_id = p_invitation_id
    and sr.route_kind = 'current'
  for update;

  if exists (
    select 1 from public.slug_registry sr
    where sr.slug = p_slug
      and (sr.invitation_id <> p_invitation_id or sr.route_kind <> 'current')
  ) then
    raise exception 'Slug is already reserved' using errcode = '23505';
  end if;

  update public.invitation_publications
  set is_current = false, unpublished_at = now()
  where invitation_id = p_invitation_id
    and is_current = true;

  insert into public.invitation_publications (
    invitation_id, invitation_version_id, published_by, is_current
  ) values (
    p_invitation_id, v_current_version_id, v_user_id, true
  ) returning id into v_publication_id;

  if v_current_slug is null then
    insert into public.slug_registry (slug, invitation_id, route_kind, created_by)
    values (p_slug, p_invitation_id, 'current', v_user_id);
  elsif v_current_slug <> p_slug then
    update public.slug_registry
    set slug = p_slug
    where slug = v_current_slug
      and invitation_id = p_invitation_id
      and route_kind = 'current';
  end if;

  return query select v_publication_id, p_slug;
end;
$$;

create or replace function public.unpublish_invitation(p_invitation_id uuid)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_workspace_id uuid;
  v_deleted_at timestamptz;
begin
  if auth.uid() is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  select i.workspace_id, i.deleted_at
    into v_workspace_id, v_deleted_at
  from public.invitations i
  where i.id = p_invitation_id
  for update;

  if not found or v_deleted_at is not null then
    raise exception 'Invitation not found' using errcode = '42501';
  end if;

  if not exists (
    select 1 from public.workspace_members wm
    where wm.workspace_id = v_workspace_id
      and wm.user_id = auth.uid()
      and wm.role in ('admin', 'editor')
  ) then
    raise exception 'Workspace editor permission required' using errcode = '42501';
  end if;

  update public.invitation_publications
  set is_current = false, unpublished_at = now()
  where invitation_id = p_invitation_id
    and is_current = true;

  if not found then
    raise exception 'Invitation is not currently published' using errcode = '22023';
  end if;
end;
$$;

revoke all on function public.publish_invitation(uuid, text) from public, anon;
revoke all on function public.unpublish_invitation(uuid) from public, anon;
grant execute on function public.publish_invitation(uuid, text) to authenticated;
grant execute on function public.unpublish_invitation(uuid) to authenticated;

-- Anonymous access is granted only through a view and only for currently published versions.
grant select (
  id, title, publication_status, deleted_at, event_starts_at, event_ends_at, timezone
) on public.invitations to anon;

grant select (
  invitation_id, invitation_version_id, is_current, unpublished_at, published_at
) on public.invitation_publications to anon;

grant select (id, invitation_id, version, content_json, created_at)
  on public.invitation_versions to anon;

grant select (slug, invitation_id, route_kind, redirect_to)
  on public.slug_registry to anon;

grant select (invitation_id, rsvp_enabled, public_fields_json)
  on public.invitation_settings to anon;

create policy invitations_select_published_public on public.invitations
  for select to anon
  using (publication_status = 'published' and deleted_at is null);

create policy invitation_publications_select_current_public on public.invitation_publications
  for select to anon
  using (
    is_current and unpublished_at is null
    and exists (
      select 1 from public.invitations i
      where i.id = invitation_publications.invitation_id
        and i.publication_status = 'published'
        and i.deleted_at is null
    )
  );

create policy invitation_versions_select_current_public on public.invitation_versions
  for select to anon
  using (
    exists (
      select 1
      from public.invitation_publications ip
      join public.invitations i on i.id = ip.invitation_id
      where ip.invitation_id = invitation_versions.invitation_id
        and ip.invitation_version_id = invitation_versions.id
        and ip.is_current
        and ip.unpublished_at is null
        and i.publication_status = 'published'
        and i.deleted_at is null
    )
  );

create policy slug_registry_select_published_public on public.slug_registry
  for select to anon
  using (
    exists (
      select 1 from public.invitations i
      where i.id = slug_registry.invitation_id
        and i.publication_status = 'published'
        and i.deleted_at is null
    )
  );

create policy invitation_settings_select_published_public on public.invitation_settings
  for select to anon
  using (
    exists (
      select 1 from public.invitations i
      where i.id = invitation_settings.invitation_id
        and i.publication_status = 'published'
        and i.deleted_at is null
    )
  );

create or replace view public.published_invitations
with (security_invoker = true)
as
select
  sr.slug,
  sr.route_kind,
  sr.redirect_to,
  i.id as invitation_id,
  i.title,
  i.event_starts_at,
  i.event_ends_at,
  i.timezone,
  iv.content_json,
  s.rsvp_enabled,
  s.public_fields_json,
  ip.published_at
from public.slug_registry sr
join public.invitations i on i.id = sr.invitation_id
join public.invitation_publications ip
  on ip.invitation_id = i.id
 and ip.is_current
 and ip.unpublished_at is null
join public.invitation_versions iv
  on iv.invitation_id = ip.invitation_id
 and iv.id = ip.invitation_version_id
left join public.invitation_settings s on s.invitation_id = i.id
where i.publication_status = 'published'
  and i.deleted_at is null;

grant select on public.published_invitations to anon, authenticated;

create table public.invitation_rsvps (
  id uuid primary key default gen_random_uuid(),
  invitation_id uuid not null references public.invitations (id) on delete restrict,
  guest_name text not null,
  guest_email text not null,
  attendance text not null,
  guest_count smallint not null default 1,
  message text,
  created_at timestamptz not null default now(),
  constraint invitation_rsvps_guest_name_length check (char_length(btrim(guest_name)) between 2 and 120),
  constraint invitation_rsvps_guest_email_length check (char_length(guest_email) between 5 and 254),
  constraint invitation_rsvps_guest_email_lower check (guest_email = lower(btrim(guest_email))),
  constraint invitation_rsvps_attendance_check check (attendance in ('attending', 'not_attending', 'maybe')),
  constraint invitation_rsvps_guest_count_check check (
    (attendance = 'not_attending' and guest_count = 0)
    or (attendance <> 'not_attending' and guest_count between 1 and 10)
  ),
  constraint invitation_rsvps_message_length check (message is null or char_length(message) <= 1000)
);

create unique index invitation_rsvps_invitation_email_uidx
  on public.invitation_rsvps (invitation_id, guest_email);

create index invitation_rsvps_invitation_created_idx
  on public.invitation_rsvps (invitation_id, created_at desc);

alter table public.invitation_rsvps enable row level security;

revoke all on public.invitation_rsvps from public, anon, authenticated;
grant select on public.invitation_rsvps to authenticated;
grant all on public.invitation_rsvps to service_role;

create policy invitation_rsvps_select_workspace_member on public.invitation_rsvps
  for select to authenticated
  using (
    exists (
      select 1
      from public.invitations i
      join public.workspace_members wm on wm.workspace_id = i.workspace_id
      where i.id = invitation_rsvps.invitation_id
        and wm.user_id = (select auth.uid())
        and wm.role in ('admin', 'editor')
    )
  );

create or replace function public.submit_invitation_rsvp(
  p_slug text,
  p_guest_name text,
  p_guest_email text,
  p_attendance text,
  p_guest_count integer default 1,
  p_message text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_invitation_id uuid;
  v_rsvp_enabled boolean;
  v_rsvp_mode text;
  v_rsvp_id uuid;
  v_guest_email text := lower(btrim(p_guest_email));
  v_guest_name text := btrim(p_guest_name);
  v_message text := nullif(btrim(p_message), '');
begin
  if p_slug is null or p_slug !~ '^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$' then
    raise exception 'Invitation slug is invalid' using errcode = '22023';
  end if;
  if v_guest_name is null or char_length(v_guest_name) not between 2 and 120 then
    raise exception 'Guest name must contain 2 to 120 characters' using errcode = '22023';
  end if;
  if v_guest_email is null or char_length(v_guest_email) not between 5 and 254
    or v_guest_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
    raise exception 'A valid guest email is required' using errcode = '22023';
  end if;
  if p_attendance is null or p_attendance not in ('attending', 'not_attending', 'maybe') then
    raise exception 'Attendance value is invalid' using errcode = '22023';
  end if;
  if p_attendance = 'not_attending' then
    if p_guest_count is distinct from 0 then
      raise exception 'Guest count must be zero when not attending' using errcode = '22023';
    end if;
  elsif p_guest_count is null or p_guest_count not between 1 and 10 then
    raise exception 'Guest count must be between 1 and 10' using errcode = '22023';
  end if;
  if v_message is not null and char_length(v_message) > 1000 then
    raise exception 'Message cannot exceed 1000 characters' using errcode = '22023';
  end if;

  select i.id, s.rsvp_enabled, s.rsvp_mode
    into v_invitation_id, v_rsvp_enabled, v_rsvp_mode
  from public.slug_registry sr
  join public.invitations i on i.id = sr.invitation_id
  join public.invitation_settings s on s.invitation_id = i.id
  join public.invitation_publications ip
    on ip.invitation_id = i.id and ip.is_current and ip.unpublished_at is null
  where sr.slug = p_slug
    and sr.route_kind = 'current'
    and i.publication_status = 'published'
    and i.deleted_at is null
  for share of i, s, ip;

  if not found or not v_rsvp_enabled or v_rsvp_mode <> 'public' then
    raise exception 'Public RSVP is not enabled for this invitation' using errcode = '42501';
  end if;

  insert into public.invitation_rsvps (
    invitation_id, guest_name, guest_email, attendance, guest_count, message
  ) values (
    v_invitation_id, v_guest_name, v_guest_email, p_attendance, p_guest_count::smallint, v_message
  ) returning id into v_rsvp_id;

  return v_rsvp_id;
exception
  when unique_violation then
    raise exception 'An RSVP already exists for this email address' using errcode = '23505';
end;
$$;

revoke all on function public.submit_invitation_rsvp(text, text, text, text, integer, text)
  from public, anon, authenticated;
grant execute on function public.submit_invitation_rsvp(text, text, text, text, integer, text)
  to anon, authenticated;

comment on view public.published_invitations is
  'Safe anonymous projection of the current immutable version of published invitations only.';
comment on table public.invitation_rsvps is
  'Private RSVP responses. Public submissions are accepted only through submit_invitation_rsvp.';
comment on function public.publish_invitation(uuid, text) is
  'Atomically publishes the current immutable invitation version and reserves or changes its public slug.';
comment on function public.unpublish_invitation(uuid) is
  'Unpublishes an invitation while preserving its current slug reservation and alias history.';
comment on function public.submit_invitation_rsvp(text, text, text, text, integer, text) is
  'Validates and stores one public RSVP per invitation and normalized guest email; returns only the response id.';
