# GitHub Pages migration assessment

Status: assessment baseline; no runtime code has been migrated yet.

## Decision

Use GitHub Pages for the static frontend, GitHub Actions for build/test/deploy, and the existing Supabase project for Auth, Postgres/RLS, Storage, and Edge Functions. Do not use Vercel as a deployment target. Do not add paid infrastructure.

## Verified current-state constraints

The current foundation branch is a Next.js 16.5.1 App Router application with these server-dependent patterns:

- `src/lib/supabase/server.ts` uses `next/headers` cookies and `@supabase/ssr` server client.
- `proxy.ts` refreshes Supabase sessions through a Next.js request proxy.
- `src/app/auth/actions.ts` uses Server Actions, `next/headers`, server redirects, and server-side workspace bootstrap.
- `src/app/auth/callback/route.ts` exchanges the PKCE code and bootstraps a workspace in a Route Handler.
- API Route Handlers exist for workspace invitation listing/creation and invitation content version writes.
- Workspace and invitation detail pages are Server Components that read the authenticated user and database directly.
- `next.config.ts` does not enable static export.
- `package.json` build script is `npm run lint && next build`.

These are not compatible with simply switching on `output: "export"`. GitHub Pages cannot execute Next.js server components, middleware/proxy, server actions, or API route handlers.

## Target architecture

1. Static Next.js export: public shell and client-rendered application routes only.
2. Supabase browser client: publishable key only; never ship service-role or secret keys.
3. Auth: browser PKCE flow; callback page exchanges the code using the browser client, then calls the existing authenticated workspace bootstrap RPC. Validate redirect allowlists in Supabase Auth.
4. Data operations: move server-only API behavior to Supabase Edge Functions where HTTP orchestration is required, or use direct Supabase client calls only where existing RLS and RPC contracts provide equivalent authorization and validation.
5. Database: retain Postgres RLS and existing transactional RPCs. Do not weaken policies to make static hosting work.
6. Public invitations: implement a narrowly scoped anonymous read interface that exposes only published invitation fields. Do not grant broad anonymous reads to base tables.
7. GitHub Actions: install from the committed lockfile, run lint/typecheck/tests, build static output, then publish the export directory to GitHub Pages.
8. Domain: keep GitHub Pages' default domain for testing; configure a custom domain only after the product is ready.

## Migration sequence

- Phase A — preserve baseline and map every server-only dependency.
- Phase B — add client-side Supabase session handling and static-compatible auth routes.
- Phase C — replace Server Actions and API Route Handlers with secure Edge Functions/RPC calls.
- Phase D — convert workspace/editor routes to client-rendered pages and handle dynamic IDs without server rendering.
- Phase E — add public invitation read path and RSVP submission with least-privilege policies.
- Phase F — add GitHub Actions Pages workflow, validate build artifact and smoke tests.
- Phase G — enable Pages and verify public access; configure custom domain later.

## Risks and acceptance criteria

- Do not enable static export until all server-only imports and routes have been removed or isolated from the exported route graph.
- Do not expose Supabase service-role credentials in GitHub Actions artifacts or browser environment variables.
- Do not deploy until signup, email confirmation, login/logout, workspace bootstrap, invitation creation, version save, public publication, and RSVP flows pass tests.
- GitHub Pages is suitable for a static frontend, not as a replacement for a backend runtime.
- Preserve the existing foundation branch and PR history; perform this work on `architecture/github-pages-migration` and review it before merging.
