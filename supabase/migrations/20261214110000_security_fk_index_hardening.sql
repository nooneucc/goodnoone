-- GOODNOONE migration: harden the pre-existing public RLS event-trigger function
-- and add covering indexes for every domain foreign key flagged by the advisor.

revoke all on function public.rls_auto_enable() from public, anon, authenticated;

create index if not exists invitation_publications_published_by_idx
  on public.invitation_publications (published_by);

create index if not exists invitation_publications_version_fk_idx
  on public.invitation_publications (invitation_id, invitation_version_id);

create index if not exists invitation_versions_created_by_idx
  on public.invitation_versions (created_by);

create index if not exists invitations_created_by_idx
  on public.invitations (created_by);

create index if not exists invitations_current_version_fk_idx
  on public.invitations (id, current_version_id);

create index if not exists invitations_template_event_type_fk_idx
  on public.invitations (template_id, event_type_id);

create index if not exists invitations_template_version_fk_idx
  on public.invitations (template_id, template_version_id);

create index if not exists slug_registry_created_by_idx
  on public.slug_registry (created_by);

create index if not exists slug_registry_redirect_fk_idx
  on public.slug_registry (redirect_to, invitation_id);

create index if not exists template_versions_created_by_idx
  on public.template_versions (created_by);

create index if not exists templates_created_by_idx
  on public.templates (created_by);

create index if not exists templates_current_version_fk_idx
  on public.templates (id, current_version_id);
