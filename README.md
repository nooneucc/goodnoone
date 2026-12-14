# GOODNOONE

SaaS platform for digital invitations. Current stage: application foundation and static-hosting migration.

## Stack

- Next.js 16 + TypeScript, exported as a static site
- GitHub Pages for frontend hosting and GitHub Actions for build/deployment
- Supabase PostgreSQL, Auth, and Storage for backend services
- No VPS and no Vercel runtime dependency

## Local development

Requirements: Node.js 22.x and npm.

1. Install dependencies: `npm install`
2. Copy `.env.example` to `.env.local`
3. Set the Supabase URL and publishable key (both are public browser configuration).
4. Start: `npm run dev`

Checks: `npm run lint`, `npm run typecheck`, and `npm run build`.

## GitHub Pages

The repository is a project site at `https://nooneucc.github.io/goodnoone/`.

- Next.js exports to `out/` with `basePath=/goodnoone` and trailing slashes.
- GitHub Actions builds and uploads the static artifact.
- Pushes to `architecture/github-pages-migration` publish a test build; pushes to `main` publish the production build. Pull requests run validation/build checks only.
- In **Settings → Pages**, the build and deployment source must be **GitHub Actions**.
- The custom domain is intentionally deferred until the application is tested and stable.

## Security boundaries

- Only the Supabase URL and publishable/anon key may be exposed to browser code.
- Never expose service-role/secret keys, database passwords, or payment secrets to browser code or static artifacts.
- Every business table in an exposed schema must have RLS and workspace authorization policies.
- Public invitation routes read only the published snapshot projection; RSVP writes are guarded by invoker permissions and RLS.
- Database changes must be versioned as reviewed migrations.

## Current migration constraints

GitHub Pages serves static files only. It does not run Next.js Server Actions, Route Handlers, middleware/proxy, or server components at request time. Auth, workspace access, and invitation editing are therefore being moved to Supabase browser Auth, RLS, and narrowly scoped RPCs. Dynamic invitation IDs use a query-based static route.

Public invitation rendering and RSVP require their own narrowly scoped public data contract and abuse controls before they can be enabled. Payment processing remains deferred until Midtrans onboarding is complete.
