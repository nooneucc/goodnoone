-- GOODNOONE migration: atomic creation of invitation drafts and initial snapshots.
-- Security model: SECURITY INVOKER so grants and RLS remain effective.

create or replace function public.create_invitation_draft(
  p_workspace_id uuid,
  p_event_type_id uuid,
  p_template_id uuid,
  p_template_version_id uuid,
  p_title text,
  p_event_starts_at timestamptz default null,
  p_event_ends_at timestamptz default null,
  p_timezone text default 'Asia/Jakarta'
)
returns table (
  invitation_id uuid,
  version_id uuid,
  version_number integer
)
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_invitation_id uuid;
  v_version_id uuid;
  v_default_data jsonb;
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  if p_title is null or char_length(btrim(p_title)) not between 2 and 160 then
    raise exception 'Invitation title must contain 2 to 160 characters'
      using errcode = '22023';
  end if;

  if p_event_ends_at is not null
    and p_event_starts_at is not null
    and p_event_ends_at <= p_event_starts_at then
    raise exception 'Event end must be later than event start'
      using errcode = '22023';
  end if;

  if p_timezone is null or char_length(btrim(p_timezone)) not between 3 and 80 then
    raise exception 'A valid timezone is required'
      using errcode = '22023';
  end if;

  if not exists (
    select 1
    from public.workspace_members wm
    where wm.workspace_id = p_workspace_id
      and wm.user_id = v_user_id
      and wm.role in ('admin', 'editor')
  ) then
    raise exception 'Workspace editor permission required'
      using errcode = '42501';
  end if;

  select tv.default_data_json
    into v_default_data
  from public.templates t
  join public.event_types et
    on et.id = t.event_type_id
  join public.template_versions tv
    on tv.template_id = t.id
   and tv.id = t.current_version_id
  where t.id = p_template_id
    and t.event_type_id = p_event_type_id
    and t.status = 'active'
    and et.is_active
    and tv.id = p_template_version_id
    and tv.published_at is not null;

  if not found then
    raise exception 'Active event type and current published template version are required'
      using errcode = '22023';
  end if;

  insert into public.invitations (
    workspace_id,
    event_type_id,
    template_id,
    template_version_id,
    title,
    publication_status,
    event_starts_at,
    event_ends_at,
    timezone,
    created_by
  ) values (
    p_workspace_id,
    p_event_type_id,
    p_template_id,
    p_template_version_id,
    btrim(p_title),
    'draft',
    p_event_starts_at,
    p_event_ends_at,
    btrim(p_timezone),
    v_user_id
  )
  returning id into v_invitation_id;

  insert into public.invitation_versions (
    invitation_id,
    version,
    content_json,
    change_summary,
    created_by
  ) values (
    v_invitation_id,
    1,
    v_default_data,
    'Initial draft',
    v_user_id
  )
  returning id into v_version_id;

  update public.invitations
  set current_version_id = v_version_id,
      updated_at = now()
  where id = v_invitation_id;

  return query select v_invitation_id, v_version_id, 1;
end;
$$;

revoke all on function public.create_invitation_draft(
  uuid, uuid, uuid, uuid, text, timestamptz, timestamptz, text
) from public, anon;
grant execute on function public.create_invitation_draft(
  uuid, uuid, uuid, uuid, text, timestamptz, timestamptz, text
) to authenticated;

comment on function public.create_invitation_draft(
  uuid, uuid, uuid, uuid, text, timestamptz, timestamptz, text
) is 'Atomically creates an invitation draft, default RSVP settings, and immutable version 1 using the active template default data.';
