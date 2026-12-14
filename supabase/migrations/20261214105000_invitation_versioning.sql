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
