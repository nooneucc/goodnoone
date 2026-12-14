# Security and FK Index Hardening

## RLS event trigger
The pre-existing `public.rls_auto_enable()` function is a SECURITY DEFINER event-trigger function attached to `ensure_rls`. It scans DDL events and enables RLS on newly created public tables.

The function is not an application RPC. EXECUTE is revoked from PUBLIC, anon, and authenticated while the existing event trigger remains installed. PostgreSQL invokes an existing event trigger independently of those runtime EXECUTE grants; CI verifies that a newly created event trigger can still call it after the revoke and that RLS is enabled on a newly created public table.

## Foreign-key indexes
Migration `20261214110000_security_fk_index_hardening.sql` adds twelve indexes corresponding to the production Supabase Performance Advisor findings. Indexes are additive; no existing index or table data is removed.

## Validation
PostgreSQL 17 CI verifies:
- anon/authenticated/PUBLIC cannot execute the SECURITY DEFINER function directly;
- the event trigger still enables RLS after the revoke;
- all twelve covering FK indexes exist.
