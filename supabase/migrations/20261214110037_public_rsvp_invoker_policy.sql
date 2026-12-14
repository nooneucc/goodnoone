-- Remove the public SECURITY DEFINER RSVP path. Public submissions now use
-- an invoker function plus column-limited INSERT privileges and an RLS check.

alter table public.invitation_rsvps
  add column public_slug text;

update public.invitation_rsvps r
set public_slug = coalesce((
  select sr.slug
  from public.slug_registry sr
  where sr.invitation_id = r.invitation_id
    and sr.route_kind = 'current'
), 'legacy-rsvp')
where public_slug is null;

alter table public.invitation_rsvps
  alter column public_slug set not null;

alter table public.invitation_rsvps
  add constraint invitation_rsvps_public_slug_format
  check (public_slug = lower(public_slug) and public_slug ~ '^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$');

alter table public.invitation_rsvps
  add constraint invitation_rsvps_guest_email_format
  check (guest_email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$');

-- The public projection must also be readable by signed-in guests because
-- Supabase assigns the authenticated role when a visitor already has a session.
drop policy invitations_select_published_public on public.invitations;
create policy invitations_select_published_public on public.invitations
  for select to anon, authenticated
  using (publication_status = 'published' and deleted_at is null);

drop policy invitation_publications_select_current_public on public.invitation_publications;
create policy invitation_publications_select_current_public on public.invitation_publications
  for select to anon, authenticated
  using (
    is_current and unpublished_at is null
    and exists (
      select 1 from public.invitations i
      where i.id = invitation_publications.invitation_id
        and i.publication_status = 'published'
        and i.deleted_at is null
    )
  );

drop policy invitation_versions_select_current_public on public.invitation_versions;
create policy invitation_versions_select_current_public on public.invitation_versions
  for select to anon, authenticated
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

drop policy slug_registry_select_published_public on public.slug_registry;
create policy slug_registry_select_published_public on public.slug_registry
  for select to anon, authenticated
  using (
    exists (
      select 1 from public.invitations i
      where i.id = slug_registry.invitation_id
        and i.publication_status = 'published'
        and i.deleted_at is null
    )
  );

drop policy invitation_settings_select_published_public on public.invitation_settings;
create policy invitation_settings_select_published_public on public.invitation_settings
  for select to anon, authenticated
  using (
    exists (
      select 1 from public.invitations i
      where i.id = invitation_settings.invitation_id
        and i.publication_status = 'published'
        and i.deleted_at is null
    )
  );

grant select (invitation_id, rsvp_enabled, rsvp_mode, public_fields_json)
  on public.invitation_settings to anon;

revoke all on public.invitation_rsvps from public, anon, authenticated;
grant select on public.invitation_rsvps to authenticated;
grant insert (
  id, public_slug, invitation_id, guest_name, guest_email, attendance, guest_count, message
) on public.invitation_rsvps to anon, authenticated;
grant all on public.invitation_rsvps to service_role;

create policy invitation_rsvps_insert_published_public on public.invitation_rsvps
  for insert to anon, authenticated
  with check (
    exists (
      select 1
      from public.slug_registry sr
      join public.invitations i on i.id = sr.invitation_id
      join public.invitation_settings s on s.invitation_id = i.id
      join public.invitation_publications ip
        on ip.invitation_id = i.id
       and ip.is_current
       and ip.unpublished_at is null
      where sr.slug = invitation_rsvps.public_slug
        and sr.invitation_id = invitation_rsvps.invitation_id
        and sr.route_kind = 'current'
        and i.publication_status = 'published'
        and i.deleted_at is null
        and s.rsvp_enabled
        and s.rsvp_mode = 'public'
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
  coalesce(s.rsvp_enabled and s.rsvp_mode = 'public', false) as rsvp_enabled,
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
security invoker
set search_path = ''
as $$
declare
  v_invitation_id uuid;
  v_rsvp_enabled boolean;
  v_rsvp_mode text;
  v_rsvp_id uuid := pg_catalog.gen_random_uuid();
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
    and i.deleted_at is null;

  if not found or not v_rsvp_enabled or v_rsvp_mode <> 'public' then
    raise exception 'Public RSVP is not enabled for this invitation' using errcode = '42501';
  end if;

  insert into public.invitation_rsvps (
    id, public_slug, invitation_id, guest_name, guest_email, attendance, guest_count, message
  ) values (
    v_rsvp_id, p_slug, v_invitation_id, v_guest_name, v_guest_email, p_attendance, p_guest_count::smallint, v_message
  );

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

comment on function public.submit_invitation_rsvp(text, text, text, text, integer, text) is
  'Validates a public RSVP using invoker privileges and an RLS-guarded insert; returns only the response id.';
