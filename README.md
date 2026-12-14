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

## Supabase Auth URL configuration

Before testing registration with email confirmation:
1. In Supabase Dashboard, open **Authentication → URL Configuration**.
2. Set **Site URL** to the canonical production URL after the production domain is chosen.
3. Add these allowed redirect URLs:
   - `http://localhost:3000/**`
   - `https://*-nooneucc.vercel.app/**` for Vercel preview deployments.
   - The exact production domain followed by `/**`.
4. Set `NEXT_PUBLIC_SITE_URL` in Vercel Production to the exact canonical production origin. Preview builds use Vercel's deployment URL.
5. If a custom confirmation email template constructs the confirmation URL manually, use `{{ .RedirectTo }}` where appropriate so the requested callback URL is preserved.

The application uses the PKCE email-confirmation callback at `/auth/callback`. The callback exchanges the one-time code for a session and creates the user's default workspace through the RLS-protected `bootstrap_default_workspace` RPC. The browser never receives a service-role key.

Preview environment variables for the identity branch are configured in Vercel using the existing Supabase project URL and publishable key. No service-role key is exposed or required by the browser.
