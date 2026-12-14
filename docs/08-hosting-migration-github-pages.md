# Hosting migration audit: GitHub Pages + Supabase

Status: audit and architecture decision only. This document does not change the running application or production services.

## Decision

Stop creating new Vercel deployments. Keep GitHub as the source repository and CI/CD control plane. Evaluate GitHub Pages as a **static frontend host**, with Supabase remaining the managed backend.

Do not switch the existing Next.js application to static export until the server-dependent features have been migrated and tested. The current application is not compatible with GitHub Pages as-is.

## Findings from the current foundation branch

The current stack is Next.js 16 App Router with Supabase SSR. The following features require a server runtime today:

- `src/app/auth/actions.ts`: Next.js Server Actions for signup, login, and logout; reads request headers and writes auth cookies.
- `src/app/auth/callback/route.ts`: server route exchanges the PKCE authorization code for a cookie-backed session and bootstraps the workspace.
- `src/app/api/v1/workspaces/[workspaceId]/invitations/route.ts`: server GET/POST API with session checks and draft-creation RPC.
- `src/app/api/v1/invitations/[invitationId]/content/route.ts`: server PATCH API, JSON Schema validation, session checks, and version-save RPC.
- `src/app/app/page.tsx` and `src/app/app/invitations/[invitationId]/page.tsx`: server-rendered authenticated pages using cookies and server Supabase client.
- `proxy.ts`: refreshes Supabase sessions through Next.js request/response cookies.
- `next.config.ts` currently has no static-export configuration.

The app therefore cannot be deployed to GitHub Pages simply by adding a Pages workflow or setting `output: "export"`.

## Target architecture

- GitHub repository: source of truth, pull requests, code review, GitHub Actions.
- GitHub Pages: static HTML/CSS/JS frontend only.
- Supabase Auth: user authentication; use browser-compatible PKCE flow and explicitly test session persistence on the Pages origin.
- Supabase Postgres: existing schema, RPCs, and RLS remain authoritative.
- Supabase Edge Functions: server-side endpoints where HTTP validation, controlled public reads, or orchestration is required. Keep functions on the existing free allocation; do not enable paid add-ons or upgrade plans.
- Supabase Storage: optional later for invitation media, after access policies and quotas are reviewed.

No service-role key, database password, or payment secret may be placed in GitHub Pages build output or any `NEXT_PUBLIC_` variable.

## Required migration work

1. Refactor authenticated pages into client-side route shells that load data from Supabase using the publishable key and RLS.
2. Replace Server Actions with browser-side Supabase Auth methods; move any privileged or multi-step operations into narrowly scoped RPCs/Edge Functions.
3. Replace the two Next.js API routes with either existing safe RPC calls or Supabase Edge Functions. Preserve input validation, authorization, optimistic concurrency, and consistent error contracts.
4. Replace the Next.js callback route with a static callback page that completes the PKCE exchange in the browser, then calls the idempotent workspace bootstrap flow. Verify confirmation links and redirect allowlists on the final Pages origin.
5. Remove dependence on `proxy.ts` and server cookie refresh; use a supported browser session strategy and test refresh, logout, expired sessions, and multiple tabs.
6. Configure static export and project-site base path. The default GitHub Pages URL for this repository is under `/goodnoone`; the build must not hardcode that path in a way that breaks a later custom-domain build.
7. Add a GitHub Actions workflow that builds and publishes the static artifact from the approved branch. Do not publish production from feature branches.
8. Test direct navigation and reload for every route on GitHub Pages, including login, registration, workspace, invitation editor, callback, and public invitation links.
9. Reassess public invitation URL and social-preview requirements before implementation.

## Important GitHub Pages limitations

- GitHub Pages does not run Next.js server components, Server Actions, route handlers, middleware/proxy, or arbitrary Node.js processes.
- Dynamic per-invitation server rendering and per-slug Open Graph metadata are not available from a static Pages build.
- A static client-rendered public invitation can load data by slug after page load, but social crawlers may not see the invitation content or dynamic preview metadata. A query-based route such as `/i/?slug=...` is technically feasible but has SEO/social-preview limitations.
- If clean slug URLs with server-generated Open Graph tags are a firm launch requirement, GitHub Pages alone is not sufficient. A separate serverless HTML-rendering endpoint or a different free hosting architecture will be required; evaluate this before committing to URL design.

## Safety and rollout

- Keep the current foundation branch and Supabase schema intact while migrating.
- Work on an isolated migration branch and use pull requests.
- Keep Vercel project/deployment configuration untouched for now; do not create any more deployments there. Removing integrations or project resources is not necessary for this migration and could be destructive.
- Do not merge the foundation PR to `main` or publish a production release until authentication, invitation editing, publication, public rendering, and RSVP tests pass.
- No domain purchase, paid hosting, paid Supabase branch, or plan upgrade is part of this work.

## Current scope gap

The existing code has invitation drafts and content editing, but the public renderer, publication/unpublication operations, RSVP submission, guest management, and billing are not complete. Hosting migration must not be treated as launch readiness.
