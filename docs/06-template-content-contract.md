# GOODNOONE — Template Content Contract v1

## Status
- Version: 1
- Purpose: stable, design-independent content model for all event categories.
- This contract is a foundation. It does not define the final visual layout or animation of a template.

## Template version fields
- `schema_json`: JSON Schema Draft 2020-12 object describing allowed content.
- `default_data_json`: initial content copied into invitation version 1 when a draft is created.
- `theme_json`: visual tokens only; not executable HTML/CSS.
- `validation_json`: validation dialect and strictness metadata.
- Published template versions are immutable. A template update must create a new version.

## Content structure
- `hero`: title, subtitle, optional cover image reference.
- `event`: event name, start/end timestamps, IANA timezone, venue name/address/maps URL.
- `hosts`: host names.
- `schedule`: ordered event sessions with stable IDs and optional start/end timestamps.
- `gallery`: media references, not embedded binary data or arbitrary HTML.
- `closing`: closing message and signature.

All content is JSON data. It must be rendered as text or validated media references. Never inject arbitrary HTML, script, CSS, or event-handler strings into the page.

## Starter catalog
Migration `20261214101500_starter_template_catalog.sql` creates one neutral starter template for each of the 16 active event types. Each template has a published version 1 and a matching initial data object. These are usable data foundations, not the final visual templates.

## Validation responsibilities
- API validates session, workspace permission, event type, template identity, published current template version, date order, timezone, and basic string bounds.
- The editor API must validate every submitted content snapshot against the selected template's `schema_json` before inserting a new immutable invitation version.
- The public renderer must only read the exact version referenced by the current publication record; it must not render `invitations.current_version_id` for published content.
- Schema evolution must be versioned. Do not silently rewrite existing invitation snapshots when a template changes.
