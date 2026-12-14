# GitHub Pages migration assessment

Status: Static browser-auth and route migration implemented; public invitation/RSVP foundations implemented; static build and database CI pass. Final Pages source configuration, Auth redirect allowlist, live browser smoke tests, and production cutover remain open. Work remains isolated on `architecture/github-pages-migration`.

## Decision

Use GitHub Pages for the static frontend, GitHub Actions for build/test/deploy, and the existing Supabase project for Auth, Postgres/RLS, Storage, and (if needed) Edge Functions. Do not use Vercel as a deployment target. Do not add paid infrastructure.

## Hosting status

- Repository metadata now reports `has_pages: true`; GitHub Pages has been enabled at repository level.
- `.github/workflows/deploy-pages.yml` builds the static export and uploads the `out/` artifact. It is configured to test-deploy from `architecture/github-pages-migration` and production-deploy from `main`; pull requests only validate/build.
- A GitHub-generated legacy Pages workflow also reported success for the migration branch, but its log shows it uploaded the repository root (`.`), not the Next.js `out/` directory. This is not evidence that the static Next.js app is correctly published.
- The static project path is configured as `/goodnoone`. Do not change Supabase Auth Site URL/redirect allowlist until the published URL is independently confirmed.

## Verified current-state constraints

The current foundation branch is a Next.js 16.5.1 App Router application with server-dependent patterns:

- Server-only files `src/lib/supabase/server.ts`, `proxy.ts`, `src/app/auth/actions.ts`, `src/app/auth/callback/route.ts`, and the two API Route Handlers have been removed from this migration branch.
- Auth routes now use browser Supabase Auth and a static PKCE callback page.
- Workspace, draft creation, invitation detail and version history now load through the browser client and RLS/RPC. Invitation detail uses a static query route (`/app/invitations/?id=...`) because GitHub Pages cannot generate arbitrary dynamic IDs.
- `next.config.ts` now uses `output: "export"`, `trailingSlash: true`, `basePath=/goodnoone`, and unoptimized static images.
- `package.json` build script is `npm run lint && next build`.
- A committed `package-lock.json` now pins the complete dependency tree; CI uses `npm ci` for reproducible installs.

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
- Existing app checks run lint, typecheck, and production build. The latest verified run on this branch passed lint, typecheck, and static build.
- The Pages workflow passed static build and artifact upload on the prior verified commit. The branch deployment condition was subsequently expanded to include the migration branch; the latest run must be rechecked after lint fixes.
- The SQL migration/RLS CI suite passed on the latest migration-branch commit.
- A Supabase Edge Function `save-invitation-content` has been added and deployed with JWT verification enabled. It performs template JSON Schema validation before calling the transactional version RPC.
- The committed npm lockfile and `npm ci` now provide reproducible dependency installation.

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

## Latest implementation status — 2026-12-14

### Implemented on `architecture/github-pages-migration`

- Browser signup/login/logout through the existing Supabase publishable client.
- Static PKCE callback page exchanges the one-time code, then calls the authenticated `bootstrap_default_workspace` RPC.
- Workspace dashboard and draft-creation page now query Supabase from the browser under existing RLS policies.
- Invitation detail/history uses a query-based static route. Content writes call the deployed `save-invitation-content` Edge Function with JWT verification; the function validates the selected template JSON Schema and calls `save_invitation_version`.
- Server Actions, Next.js API routes, server Supabase client, and session proxy were removed from the static application path.
- Next static export and the GitHub Actions Pages build/upload workflow are configured.
- Public Supabase publishable key is used in the public build; no service-role key is included in the browser bundle.

### Verified

- Latest application validation: lint, TypeScript typecheck, and static production build passed.
- Latest SQL migration/RLS test workflow passed.
- GitHub Pages build and artifact upload passed.
- The GitHub Pages system workflow reported success for the migration branch. The live URL still requires a real browser smoke test and Supabase Auth redirect configuration.

### Remaining blockers before calling the migration complete

1. Add and test publication/unpublication RPCs; the current database foundation contains slug management and publication tables but no complete publish lifecycle operation.
2. Add a safe anonymous read projection for published invitations. Do not expose base invitation/version tables broadly.
3. Implement public invitation renderer and RSVP submission, including duplicate-response handling and abuse controls.
4. Add browser-level end-to-end tests for signup, confirmation, login/logout, workspace bootstrap, draft creation, version save, publish/unpublish and RSVP.
5. Confirm the actual Pages URL, then update Supabase Auth Site URL and allowed redirects from the old Vercel URL.
6. Verify the live Pages site, then merge the migration PR into the foundation branch. The existing foundation-to-main PR remains a separate release gate.
7. Commit a reproducible npm lockfile before production release.

### Security note

The invitation version schema check must remain inside the deployed Edge Function; the browser-side AJV check is only for immediate user feedback. Do not replace the Edge Function call with a direct browser RPC call. The function currently allows the default GitHub Pages origin and localhost; update the allowlist when a custom domain is selected.

## Latest verification update — 2026-12-14

- The static-export build, lint, TypeScript checks, Edge Function Deno type check, and AJV runtime smoke test passed in GitHub Actions.
- The SQL CI suite passed for the current branch, including the public invitation/RSVP migration and the invoker/RLS hardening migration.
- Public invitation rendering now reads the immutable published version through `published_invitations`; the public projection is a `security_invoker` view.
- RSVP submissions now use a `SECURITY INVOKER` function and RLS-guarded insert path. Anonymous users can submit but cannot read RSVP rows or publish invitations. Supabase security advisors returned no findings after applying the hardening migration.
- `save-invitation-content` is deployed with JWT verification enabled; it validates the content against the template JSON Schema before calling the versioning RPC.
- Signup now stores the full name and workspace bootstrap details in Supabase signup metadata instead of putting those values in the email callback URL. The callback still accepts the old query parameters for already-issued confirmation links.
- A missing invitation ID now renders a clear editor error instead of remaining in a loading state.
- The custom Pages workflow now permits test deployment from the migration branch and production deployment from `main`. Pull requests still do not deploy. The latest migration-branch build, static export, artifact upload, and `actions/deploy-pages` deployment all completed successfully; GitHub reported the published URL as `https://nooneucc.github.io/goodnoone/`.
- Important: the GitHub-generated `pages build and deployment` workflow is still building from the repository root (`path: .`), not from Next.js `out/`. Therefore its successful deployment does not by itself prove the Next.js application artifact is live. The repository Pages source must be set to **GitHub Actions** in Settings → Pages, and the custom workflow's deployment job must complete successfully before claiming the static app is published.
- Supabase Auth Site URL and redirect allowlist still require updating to the confirmed Pages callback URL. The current connector does not expose the Auth URL configuration controls, so this setting cannot be changed from the available project tools.
- Live signup/email-confirmation/login/editor/public-RSVP browser tests remain outstanding. Supabase Auth Site URL and redirect allowlist still need the GitHub Pages callback URL. Do not merge PR #13 or declare production launch complete until those checks pass.


### Reproducibility and migration history

- Added and committed `package-lock.json` (generated from the pinned package versions); both application checks and Pages builds now use `npm ci`.
- Reconciled the nine local migration filenames with the nine migration versions already recorded by the remote Supabase project. The disposable PostgreSQL workflow now applies the files in that exact order, avoiding duplicate reapplication or migration-history drift during future CLI deployments.
- The remote project reports all nine migrations applied, including `public_rsvp_invoker_policy`; the database security checks confirm anonymous RSVP submission is allowed while anonymous RSVP row reads and invitation publication are denied.
