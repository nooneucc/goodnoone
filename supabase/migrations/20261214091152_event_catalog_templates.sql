-- GOODNOONE migration: event catalog and versioned template foundation
-- Applied only after PostgreSQL 17 disposable CI validation.

create table public.event_types (
  id uuid primary key default gen_random_uuid(),
  code text not null,
  name text not null,
  description text,
  is_active boolean not null default true,
  sort_order integer not null default 100,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint event_types_code_key unique (code),
  constraint event_types_code_format check (code ~ '^[a-z][a-z0-9_]{1,62}$'),
  constraint event_types_name_length check (char_length(btrim(name)) between 2 and 100),
  constraint event_types_sort_order_nonnegative check (sort_order >= 0)
);

create table public.templates (
  id uuid primary key default gen_random_uuid(),
  event_type_id uuid not null references public.event_types (id) on delete restrict,
  code text not null,
  name text not null,
  description text,
  status text not null default 'draft',
  current_version_id uuid,
  sort_order integer not null default 100,
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint templates_code_key unique (code),
  constraint templates_code_format check (code ~ '^[a-z][a-z0-9_-]{1,62}$'),
  constraint templates_name_length check (char_length(btrim(name)) between 2 and 120),
  constraint templates_status_check check (status in ('draft', 'active', 'archived')),
  constraint templates_sort_order_nonnegative check (sort_order >= 0),
  constraint templates_active_requires_current_version check (
    status <> 'active' or current_version_id is not null
  )
);

create table public.template_versions (
  id uuid primary key default gen_random_uuid(),
  template_id uuid not null references public.templates (id) on delete restrict,
  version integer not null,
  schema_json jsonb not null,
  default_data_json jsonb not null default '{}'::jsonb,
  theme_json jsonb not null default '{}'::jsonb,
  validation_json jsonb not null default '{}'::jsonb,
  published_at timestamptz,
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  constraint template_versions_template_version_key unique (template_id, version),
  constraint template_versions_template_id_key unique (template_id, id),
  constraint template_versions_version_positive check (version > 0),
  constraint template_versions_schema_object check (jsonb_typeof(schema_json) = 'object'),
  constraint template_versions_default_data_object check (jsonb_typeof(default_data_json) = 'object'),
  constraint template_versions_theme_object check (jsonb_typeof(theme_json) = 'object'),
  constraint template_versions_validation_object check (jsonb_typeof(validation_json) = 'object')
);

alter table public.templates
  add constraint templates_current_version_fk
  foreign key (id, current_version_id)
  references public.template_versions (template_id, id)
  deferrable initially deferred;

create index event_types_active_sort_idx
  on public.event_types (sort_order, name) where is_active;

create index templates_event_type_status_sort_idx
  on public.templates (event_type_id, status, sort_order);

create index template_versions_template_version_desc_idx
  on public.template_versions (template_id, version desc);

alter table public.event_types enable row level security;
alter table public.templates enable row level security;
alter table public.template_versions enable row level security;

revoke all on public.event_types, public.templates, public.template_versions from anon, authenticated;
grant select on public.event_types, public.templates, public.template_versions to authenticated;
grant all on public.event_types, public.templates, public.template_versions to service_role;

create policy event_types_select_active on public.event_types
  for select to authenticated using (is_active);

create policy templates_select_active on public.templates
  for select to authenticated using (status = 'active');

create policy template_versions_select_published_active on public.template_versions
  for select to authenticated using (
    published_at is not null
    and exists (
      select 1
      from public.templates t
      where t.id = template_versions.template_id
        and t.status = 'active'
    )
  );

-- A template can only be activated when its selected version exists and is published.
create or replace function private.enforce_active_template_version()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_published_at timestamptz;
begin
  if new.status = 'active' then
    if new.current_version_id is null then
      raise exception 'An active template must select a published version'
        using errcode = '23514';
    end if;

    select tv.published_at
      into v_published_at
    from public.template_versions tv
    where tv.template_id = new.id
      and tv.id = new.current_version_id;

    if not found or v_published_at is null then
      raise exception 'An active template must select a published version belonging to itself'
        using errcode = '23514';
    end if;
  end if;

  return new;
end;
$$;

create trigger templates_require_published_current_version
  before insert or update of status, current_version_id
  on public.templates
  for each row execute function private.enforce_active_template_version();

-- Published versions are immutable. A draft can be published once by setting published_at.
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
    raise exception 'Published template versions are immutable; create a new version'
      using errcode = '55000';
  end if;

  return new;
end;
$$;

create trigger template_versions_immutable_after_publish
  before update or delete on public.template_versions
  for each row execute function private.prevent_published_template_version_mutation();

revoke all on function private.enforce_active_template_version() from public, anon, authenticated;
revoke all on function private.prevent_published_template_version_mutation() from public, anon, authenticated;

insert into public.event_types (code, name, description, sort_order) values
  ('wedding', 'Pernikahan', 'Undangan akad, resepsi, dan rangkaian acara pernikahan.', 10),
  ('engagement', 'Pertunangan', 'Acara lamaran dan pertunangan.', 20),
  ('anniversary', 'Hari Jadi', 'Perayaan hari jadi atau ulang tahun pernikahan.', 30),
  ('birthday', 'Ulang Tahun', 'Perayaan ulang tahun anak maupun dewasa.', 40),
  ('baby_shower', 'Baby Shower', 'Perayaan menyambut kelahiran bayi.', 50),
  ('aqiqah', 'Aqiqah', 'Acara aqiqah dan syukuran kelahiran.', 60),
  ('circumcision', 'Khitan', 'Acara khitan atau syukuran.', 70),
  ('graduation', 'Wisuda', 'Perayaan kelulusan dan wisuda.', 80),
  ('corporate', 'Acara Perusahaan', 'Acara internal, peluncuran, dan perayaan perusahaan.', 90),
  ('seminar', 'Seminar', 'Seminar, lokakarya, dan sesi pembelajaran.', 100),
  ('conference', 'Konferensi', 'Konferensi, forum, dan pertemuan profesional.', 110),
  ('reunion', 'Reuni', 'Reuni sekolah, kampus, keluarga, atau komunitas.', 120),
  ('religious', 'Acara Keagamaan', 'Acara keagamaan dan perayaan hari besar.', 130),
  ('community', 'Acara Komunitas', 'Pertemuan, kegiatan, dan perayaan komunitas.', 140),
  ('memorial', 'Peringatan', 'Acara mengenang dan peringatan khusus.', 150),
  ('other', 'Acara Lainnya', 'Kategori umum untuk acara di luar daftar.', 999)
on conflict (code) do nothing;

comment on table public.event_types is 'Managed event category catalog. Client roles can read active categories only.';
comment on table public.templates is 'Template catalog. Active templates point to a published current version.';
comment on table public.template_versions is 'Versioned template schema and defaults. Published versions are immutable.';
comment on column public.templates.current_version_id is 'Selected published version; composite FK guarantees it belongs to this template.';
comment on column public.template_versions.schema_json is 'Validated schema describing sections, fields, types, constraints, and upload rules.';
