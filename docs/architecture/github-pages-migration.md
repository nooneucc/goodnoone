# GitHub Pages migration assessment

Status: Phase A audit expanded; runtime migration has not started. Work remains isolated on `architecture/github-pages-migration`.

## Decision

Use GitHub Pages for the static frontend, GitHub Actions for build/test/deploy, and the existing Supabase project for Auth, Postgres/RLS, Storage, and (if needed) Edge Functions. Do not use Vercel as a deployment target. Do not add paid infrastructure.

## Hosting status

- Repository metadata now reports `has_pages: true`; GitHub Pages has been enabled at repository level.
- This does not prove a working site deployment. No Pages deployment workflow exists in `.github/workflows` yet, and the current app is not statically exportable.
- Keep the Pages publishing source/workflow untouched until a static artifact can be built and validated. Do not update Supabase Auth Site URL/redirect URLs until the actual Pages URL and route behavior are confirmed.

## Verified current-state constraints

The current foundation branch is a Next.js 16.5.1 App Router application with server-dependent patterns:

- `src/lib/supabase/server.ts` uses `next/headers` cookies and `@supabase/ssr` server client.
- `proxy.ts` refreshes Supabase sessions through a Next.js request proxy.
- `src/app/auth/actions.ts` uses Server Actions, `next/headers`, server redirects, and server-side workspace bootstrap.
- `src/app/auth/callback/route.ts` exchanges the PKCE code and bootstraps a workspace in a Route Handler.
- API Route Handlers exist for workspace invitation listing/creation and invitation content version writes.
- Workspace and invitation detail pages are Server Components that read the authenticated user and database directly.
- `next.config.ts` does not enable static export.
- `package.json` build script is `npm run lint && next build`.
- Root repository listing did not show a committed npm lockfile. Current CI uses `npm install --no-package-lock`, which is not a reproducible dependency installation contract for deployment.

These are not compatible with simply switching on `output: "export"`. GitHub Pages cannot execute Next.js server components, middleware/proxy, server actions, or API route handlers.

## Route-by-route migration inventory

| Current route/file | Current behavior | Static-hosting migration |
| --- | --- | --- |
| `src/app/page.tsx` | Public landing page; static links to login/register | Keep as static page; configure base path and trailing slash-safe links. |
| `src/app/login/page.tsx`, `src/app/register/page.tsx` | Server page wrapper around client auth form | Convert to static client routes; parse query parameters client-side where needed. |
| `src/components/auth-form.tsx` | Uses `useActionState` with server actions | Replace with browser Supabase Auth calls; preserve validation and useful error states. |
| `src/app/auth/actions.ts` | Signup/login/logout Server Actions and server-derived callback origin | Remove from static route graph; use browser Auth methods and a configured canonical site URL. |
| `src/app/auth/callback/route.ts` | Server PKCE exchange, workspace bootstrap, redirects | Replace with a client callback page that exchanges PKCE code and invokes authenticated bootstrap RPC. Avoid trusting workspace metadata from URL without validation. |
| `src/app/app/page.tsx` | Authenticated Server Component; reads workspace/profile/invitations | Replace with client route; use browser session and RLS-scoped queries; bootstrap missing workspace via existing RPC. |
| `src/app/app/invitations/new/page.tsx` | Server loads workspace, event types and published templates | Replace with client data loading; ensure RLS policies permit only intended authenticated reads. |
| `src/app/app/invitations/[invitationId]/page.tsx` | Server loads invitation, current version and history | Replace with client data loading; keep workspace membership and editor authorization enforced by RLS/RPC. |
| `src/app/api/v1/workspaces/[workspaceId]/invitations/route.ts` | Authenticated GET/POST; validates and calls `create_invitation_draft` | Replace with direct authenticated RPC/query only after equivalent validation and RLS are verified, or a Supabase Edge Function. |
| `src/app/api/v1/invitations/[invitationId]/content/route.ts` | Authenticates, validates against template JSON Schema, calls `save_invitation_version` | Move schema validation and write orchestration to Edge Function or a carefully designed database RPC; do not move validation solely to untrusted browser code. |
| `src/lib/supabase/client.ts` | Existing browser client using publishable key | Reuse after confirming environment and static path configuration. |
| `src/lib/supabase/server.ts`, `proxy.ts` | Cookie-backed server client and session refresh proxy | Remove from exported application path after all consumers migrate; do not delete prematurely. |

## CI and repository findings

- Existing workflows: `.github/workflows/app-checks.yml` and `.github/workflows/identity-workspace-db-tests.yml`.
- `app-checks.yml` runs on pull requests targeting `main` and `foundation/nextjs-app-scaffold`, but its push branch list does not include `architecture/github-pages-migration`.
- Existing app checks run lint, typecheck, and a Next.js production build with placeholder public Supabase values. This is not yet a static-export verification.
- Current app checks use `npm install --no-audit --no-fund --no-package-lock`; pinning via a committed lockfile should be addressed before adding a Pages deployment workflow.
- No `supabase/functions` directory was present in the audited branch. Existing application behavior currently relies on database RPCs and Next.js server routes.

## Target architecture

1. Static Next.js export: public shell and client-rendered application routes only.
2. Supabase browser client: publishable key only; never ship service-role or secret keys.
3. Auth: browser PKCE flow; callback page exchanges the code using the browser client, then calls the existing authenticated workspace bootstrap RPC. Validate redirect allowlists in Supabase Auth.
4. Data operations: move server-only API behavior to Supabase Edge Functions where HTTP orchestration is required, or use direct Supabase client calls only where existing RLS and RPC contracts provide equivalent authorization and validation.
5. Database: retain Postgres RLS and existing transactional RPCs. Do not weaken policies to make static hosting work.
6. Public invitations: implement a narrowly scoped anonymous read interface that exposes only published invitation fields. Do not grant broad anonymous reads to base tables.
7. GitHub Actions: install from a committed lockfile, run lint/typecheck/tests, build static output, then publish the export directory to GitHub Pages.
8. Domain: keep GitHub Pages' default domain for testing; configure a custom domain only after the product is ready.

## Migration sequence

- Phase A — preserve baseline and map every server-only dependency. Current audit now identifies app routes, API handlers, auth modules, CI and missing Edge Functions.
- Phase B — add client-side Supabase session handling and static-compatible auth routes.
- Phase C — replace Server Actions and API Route Handlers with secure Edge Functions/RPC calls.
- Phase D — convert workspace/editor routes to client-rendered pages and handle dynamic IDs without server rendering.
- Phase E — add public invitation read path and RSVP submission with least-privilege policies.
- Phase F — add GitHub Actions Pages workflow, validate build artifact and smoke tests.
- Phase G — publish the verified artifact and confirm public access; configure custom domain later.

## Risks and acceptance criteria

- Do not enable static export until all server-only imports and routes have been removed or isolated from the exported route graph.
- Do not expose Supabase service-role credentials in GitHub Actions artifacts or browser environment variables.
- Do not deploy until signup, email confirmation, login/logout, workspace bootstrap, invitation creation, version save, public publication, and RSVP flows pass tests.
- GitHub Pages is suitable for a static frontend, not as a replacement for a backend runtime.
- Preserve the existing foundation branch and PR history; perform this work on `architecture/github-pages-migration` and review it before merging.
