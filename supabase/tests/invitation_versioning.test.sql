\set ON_ERROR_STOP on

set role authenticated;
set request.jwt.claim.sub = '22222222-2222-4222-8222-222222222222';

do $$
declare
  v_invitation_id uuid;
  v_old_version_id uuid;
  v_new_version_id uuid;
  v_new_version integer;
  v_count integer;
  v_conflict_rejected boolean := false;
begin
  select i.id, i.current_version_id
    into v_invitation_id, v_old_version_id
  from public.invitations i
  where i.title = 'Pernikahan Contoh'
  limit 1;

  select s.version_id, s.version_number
    into v_new_version_id, v_new_version
  from public.save_invitation_version(
    v_invitation_id,
    1,
    '{"hero":{"title":"Konten versi dua"},"event":{"startsAt":"2027-06-12T09:00:00+07:00","endsAt":"2027-06-12T12:00:00+07:00","timezone":"Asia/Jakarta"}}'::jsonb,
    'Mengubah judul dan waktu'
  ) s;

  if v_new_version <> 2 or v_new_version_id is null then
    raise exception 'Version RPC did not append version 2';
  end if;

  select count(*) into v_count
  from public.invitation_versions
  where invitation_id = v_invitation_id and version in (1, 2);

  if v_count <> 2 then
    raise exception 'Expected two immutable versions, found %', v_count;
  end if;

  if (select current_version_id from public.invitations where id = v_invitation_id)
    <> v_new_version_id then
    raise exception 'Invitation current_version_id did not advance';
  end if;

  if not exists (
    select 1 from public.invitation_publications
    where invitation_id = v_invitation_id
      and invitation_version_id = v_old_version_id
      and not is_current
  ) then
    raise exception 'Editing draft content changed the historical publication snapshot';
  end if;

  if not exists (
    select 1 from public.invitations
    where id = v_invitation_id
      and event_starts_at = '2027-06-12T09:00:00+07:00'::timestamptz
      and event_ends_at = '2027-06-12T12:00:00+07:00'::timestamptz
      and timezone = 'Asia/Jakarta'
  ) then
    raise exception 'Invitation event metadata was not synchronized with content';
  end if;

  begin
    perform * from public.save_invitation_version(
      v_invitation_id, 1, '{"stale":true}'::jsonb, 'Stale write'
    );
  exception when serialization_failure then
    v_conflict_rejected := true;
  end;

  if not v_conflict_rejected then
    raise exception 'Stale expected version was not rejected';
  end if;
end
$$;

set request.jwt.claim.sub = '33333333-3333-4333-8333-333333333333';
do $$
declare
  v_invitation_id uuid;
  rejected boolean := false;
begin
  select id into v_invitation_id from public.invitations where title = 'Pernikahan Contoh' limit 1;
  begin
    perform * from public.save_invitation_version(v_invitation_id, 2, '{"x":1}'::jsonb, null);
  exception when insufficient_privilege then
    rejected := true;
  end;
  if not rejected then raise exception 'Viewer unexpectedly edited invitation content'; end if;
end
$$;

reset role;
set role anon;
do $$
declare
  rejected boolean := false;
begin
  begin
    perform * from public.save_invitation_version(gen_random_uuid(), 1, '{}'::jsonb, null);
  exception when insufficient_privilege then
    rejected := true;
  end;
  if not rejected then raise exception 'Anonymous role unexpectedly executed version RPC'; end if;
end
$$;
reset role;

select 'invitation_versioning tests passed' as result;
