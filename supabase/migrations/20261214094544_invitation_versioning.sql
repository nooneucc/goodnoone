-- Keep the initial snapshot aligned with the event metadata supplied at draft creation.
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
returns table (invitation_id uuid, version_id uuid, version_number integer)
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
    raise exception 'Invitation title must contain 2 to 160 characters' using errcode = '22023';
  end if;
  if p_event_ends_at is not null and p_event_starts_at is not null
    and p_event_ends_at <= p_event_starts_at then
    raise exception 'Event end must be later than event start' using errcode = '22023';
  end if;
  if p_timezone is null or char_length(btrim(p_timezone)) not between 3 and 80 then
    raise exception 'A valid timezone is required' using errcode = '22023';
  end if;
  if not exists (
    select 1 from public.workspace_members wm
    where wm.workspace_id = p_workspace_id and wm.user_id = v_user_id
      and wm.role in ('admin', 'editor')
  ) then
    raise exception 'Workspace editor permission required' using errcode = '42501';
  end if;

  select tv.default_data_json into v_default_data
  from public.templates t
  join public.event_types et on et.id = t.event_type_id
  join public.template_versions tv on tv.template_id = t.id and tv.id = t.current_version_id
  where t.id = p_template_id and t.event_type_id = p_event_type_id
    and t.status = 'active' and et.is_active
    and tv.id = p_template_version_id and tv.published_at is not null;

  if not found then
    raise exception 'Active event type and current published template version are required'
      using errcode = '22023';
  end if;

  v_default_data := jsonb_set(v_default_data, '{event,startsAt}',
    coalesce(to_jsonb(p_event_starts_at), 'null'::jsonb), true);
  v_default_data := jsonb_set(v_default_data, '{event,endsAt}',
    coalesce(to_jsonb(p_event_ends_at), 'null'::jsonb), true);
  v_default_data := jsonb_set(v_default_data, '{event,timezone}',
    to_jsonb(btrim(p_timezone)), true);

  insert into public.invitations (
    workspace_id, event_type_id, template_id, template_version_id, title,
    publication_status, event_starts_at, event_ends_at, timezone, created_by
  ) values (
    p_workspace_id, p_event_type_id, p_template_id, p_template_version_id, btrim(p_title),
    'draft', p_event_starts_at, p_event_ends_at, btrim(p_timezone), v_user_id
  ) returning id into v_invitation_id;

  insert into public.invitation_versions (
    invitation_id, version, content_json, change_summary, created_by
  ) values (
    v_invitation_id, 1, v_default_data, 'Initial draft', v_user_id
  ) returning id into v_version_id;

  update public.invitations
  set current_version_id = v_version_id, updated_at = now()
  where id = v_invitation_id;

  return query select v_invitation_id, v_version_id, 1;
end;
$$;

-- GOODNOONE migration: append immutable invitation content versions with optimistic concurrency.

create or replace function public.save_invitation_version(
  p_invitation_id uuid,
  p_expected_version integer,
  p_content_json jsonb,
  p_change_summary text default null
)
returns table (
  version_id uuid,
  version_number integer
)
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_workspace_id uuid;
  v_current_version_id uuid;
  v_current_version integer;
  v_deleted_at timestamptz;
  v_publication_status text;
  v_existing_start timestamptz;
  v_existing_end timestamptz;
  v_existing_timezone text;
  v_new_start timestamptz;
  v_new_end timestamptz;
  v_new_timezone text;
  v_event jsonb;
  v_new_version_id uuid;
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  if p_expected_version is null or p_expected_version < 1 then
    raise exception 'Expected version must be a positive integer' using errcode = '22023';
  end if;

  if p_content_json is null or jsonb_typeof(p_content_json) <> 'object' then
    raise exception 'Invitation content must be a JSON object' using errcode = '22023';
  end if;

  if p_change_summary is not null and char_length(p_change_summary) > 500 then
    raise exception 'Change summary cannot exceed 500 characters' using errcode = '22023';
  end if;

  select i.workspace_id, i.current_version_id, i.deleted_at,
         i.publication_status, i.event_starts_at, i.event_ends_at, i.timezone
    into v_workspace_id, v_current_version_id, v_deleted_at,
         v_publication_status, v_existing_start, v_existing_end, v_existing_timezone
  from public.invitations i
  where i.id = p_invitation_id
  for update;

  if not found or v_deleted_at is not null or v_publication_status = 'archived' then
    raise exception 'Invitation not found or not editable' using errcode = '42501';
  end if;

  if not exists (
    select 1
    from public.workspace_members wm
    where wm.workspace_id = v_workspace_id
      and wm.user_id = v_user_id
      and wm.role in ('admin', 'editor')
  ) then
    raise exception 'Workspace editor permission required' using errcode = '42501';
  end if;

  select iv.version into v_current_version
  from public.invitation_versions iv
  where iv.id = v_current_version_id
    and iv.invitation_id = p_invitation_id;

  if not found then
    raise exception 'Current invitation version is missing' using errcode = '23503';
  end if;

  if v_current_version <> p_expected_version then
    raise exception 'Invitation version conflict: expected %, current %',
      p_expected_version, v_current_version
      using errcode = '40001';
  end if;

  v_event := p_content_json -> 'event';
  v_new_start := v_existing_start;
  v_new_end := v_existing_end;
  v_new_timezone := v_existing_timezone;

  if jsonb_typeof(v_event) = 'object' then
    if v_event ? 'startsAt' then
      if v_event -> 'startsAt' = 'null'::jsonb then
        v_new_start := null;
      else
        v_new_start := (v_event ->> 'startsAt')::timestamptz;
      end if;
    end if;

    if v_event ? 'endsAt' then
      if v_event -> 'endsAt' = 'null'::jsonb then
        v_new_end := null;
      else
        v_new_end := (v_event ->> 'endsAt')::timestamptz;
      end if;
    end if;

    if nullif(btrim(v_event ->> 'timezone'), '') is not null then
      v_new_timezone := btrim(v_event ->> 'timezone');
    end if;
  end if;

  if v_new_start is not null and v_new_end is not null and v_new_end <= v_new_start then
    raise exception 'Event end must be later than event start' using errcode = '22023';
  end if;

  insert into public.invitation_versions (
    invitation_id, version, content_json, change_summary, created_by
  ) values (
    p_invitation_id, v_current_version + 1, p_content_json,
    nullif(btrim(p_change_summary), ''), v_user_id
  )
  returning id into v_new_version_id;

  update public.invitations
  set current_version_id = v_new_version_id,
      event_starts_at = v_new_start,
      event_ends_at = v_new_end,
      timezone = v_new_timezone,
      updated_at = now()
  where id = p_invitation_id;

  return query select v_new_version_id, v_current_version + 1;
end;
$$;

revoke all on function public.save_invitation_version(uuid, integer, jsonb, text)
  from public, anon;
grant execute on function public.save_invitation_version(uuid, integer, jsonb, text)
  to authenticated;

comment on function public.save_invitation_version(uuid, integer, jsonb, text)
  is 'Atomically appends an immutable invitation content snapshot and rejects stale edits using expected version numbers.';
