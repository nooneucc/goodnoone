-- GOODNOONE migration: publish one neutral starter template for every active event category.
-- This is a content/schema foundation, not a final visual design.

insert into public.templates (
  event_type_id, code, name, description, status, sort_order
)
select
  et.id,
  'starter-' || et.code,
  'Starter — ' || et.name,
  'Template fondasi netral untuk kategori ' || et.name || '. Struktur konten awal, bukan desain visual final.',
  'draft',
  1
from public.event_types et
where et.is_active
on conflict (code) do nothing;

-- Insert published version rows in a separate statement so the activation trigger
-- can read them under PostgreSQL's statement-level snapshot rules.
insert into public.template_versions (
  template_id, version, schema_json, default_data_json,
  theme_json, validation_json, published_at
)
select
  t.id,
  1,
  '{
  "$schema":"https://json-schema.org/draft/2020-12/schema",
  "title":"GOODNOONE Invitation Content",
  "type":"object",
  "additionalProperties":false,
  "required":["hero","event","hosts","schedule","gallery","closing"],
  "properties":{
    "hero":{"type":"object","additionalProperties":false,"required":["title","subtitle","coverImage"],"properties":{"title":{"type":"string","minLength":2,"maxLength":120},"subtitle":{"type":"string","maxLength":180},"coverImage":{"type":["string","null"],"maxLength":2048}}},
    "event":{"type":"object","additionalProperties":false,"required":["name","startsAt","endsAt","timezone","venue"],"properties":{"name":{"type":"string","minLength":2,"maxLength":120},"startsAt":{"type":["string","null"],"format":"date-time"},"endsAt":{"type":["string","null"],"format":"date-time"},"timezone":{"type":"string","minLength":3,"maxLength":80},"venue":{"type":"object","additionalProperties":false,"required":["name","address","mapsUrl"],"properties":{"name":{"type":"string","maxLength":160},"address":{"type":"string","maxLength":500},"mapsUrl":{"type":"string","maxLength":2048}}}}},
    "hosts":{"type":"object","additionalProperties":false,"required":["names"],"properties":{"names":{"type":"array","maxItems":10,"items":{"type":"string","minLength":1,"maxLength":100}}}},
    "schedule":{"type":"array","maxItems":30,"items":{"type":"object","additionalProperties":false,"required":["id","title","startsAt","endsAt"],"properties":{"id":{"type":"string","minLength":1,"maxLength":80},"title":{"type":"string","minLength":1,"maxLength":120},"startsAt":{"type":["string","null"],"format":"date-time"},"endsAt":{"type":["string","null"],"format":"date-time"}}}},
    "gallery":{"type":"array","maxItems":20,"items":{"type":"string","maxLength":2048}},
    "closing":{"type":"object","additionalProperties":false,"required":["message","signature"],"properties":{"message":{"type":"string","maxLength":1000},"signature":{"type":"string","maxLength":120}}}
  }
}'::jsonb,
  jsonb_build_object(
    'hero', jsonb_build_object(
      'title', 'Undangan ' || et.name,
      'subtitle', 'Dengan hormat, kami mengundang Anda untuk hadir.',
      'coverImage', null
    ),
    'event', jsonb_build_object(
      'name', et.name, 'startsAt', null, 'endsAt', null,
      'timezone', 'Asia/Jakarta',
      'venue', jsonb_build_object('name', '', 'address', '', 'mapsUrl', '')
    ),
    'hosts', jsonb_build_object('names', '[]'::jsonb),
    'schedule', '[]'::jsonb,
    'gallery', '[]'::jsonb,
    'closing', jsonb_build_object(
      'message', 'Merupakan suatu kehormatan bagi kami apabila Anda berkenan hadir.',
      'signature', ''
    )
  ),
  jsonb_build_object('theme', 'starter-neutral', 'palette', 'neutral', 'typography', 'system'),
  jsonb_build_object(
    'schemaDialect', 'https://json-schema.org/draft/2020-12/schema',
    'strict', true
  ),
  now()
from public.templates t
join public.event_types et on et.id = t.event_type_id
where t.code like 'starter-%'
  and t.current_version_id is null
  and not exists (
    select 1 from public.template_versions existing
    where existing.template_id = t.id and existing.version = 1
  );

update public.templates t
set status = 'active',
    current_version_id = tv.id,
    updated_at = now()
from public.template_versions tv
where tv.template_id = t.id
  and tv.version = 1
  and tv.published_at is not null
  and t.code like 'starter-%'
  and t.current_version_id is null;

comment on table public.templates is 'Template catalog. Active templates point to a published current version. Starter templates provide a neutral content foundation.';
