# GOODNOONE

SaaS platform for digital invitations. Current stage: application foundation only.

## Stack
- Next.js 16 + TypeScript
- Supabase PostgreSQL, Auth, and Storage
- Vercel hosting
- Modular monolith architecture

## Local development
Requirements: Node.js 22.x and npm.
1. Install dependencies: `npm install`
2. Copy `.env.example` to `.env.local`
3. Set `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` from Supabase project settings.
4. Start: `npm run dev`

Checks: `npm run lint`, `npm run typecheck`, and `npm run build`.

## Security boundaries
- Only the Supabase URL and publishable key may use the `NEXT_PUBLIC_` prefix.
- Never expose service-role/secret keys, database passwords, or payment secrets to browser code.
- Every business table in an exposed schema must have RLS and workspace ownership policies.
- Public invitation routes must return an explicit safe projection, not private table rows.
- Database changes must be versioned as reviewed migrations.

## Current scope
This scaffold does not implement registration, workspace bootstrap, templates, invitation editor, publishing, guests, RSVP, billing, or database migrations. Implement these as separate stages following `docs/`.
