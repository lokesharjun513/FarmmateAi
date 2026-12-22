-- pincode_locations RLS + Supabase security
-- =============================================================================
-- Run this AFTER migrations have completed (final migration: 3c4d5e6f7g8h).
-- This script is safe to run multiple times — each block uses CREATE OR REPLACE
-- or IF NOT EXISTS / IF EXISTS guards.
--
-- In local PostgreSQL (no RLS needed for development):
--   psql -h localhost -U postgres -d farmate_ai -f security/pincode_locations_rls.sql
--
-- In Supabase (via SQL Editor or migration):
--   Apply this script as a SQL migration in the Supabase dashboard or via the
--   local Supabase Studio → SQL Editor.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. ENABLE RLS
-- -----------------------------------------------------------------------------
-- pincode_locations stores reference data (LGD villages).  It should be
-- publicly readable but not writable through the PostgREST API (anon/auth).
-- FastAPI bypasses RLS when connecting as the `postgres` role.
ALTER TABLE pincode_locations ENABLE ROW LEVEL SECURITY;

-- -----------------------------------------------------------------------------
-- 2. READ POLICY — anon + authenticated
-- -----------------------------------------------------------------------------
-- Every user can read PIN code mappings.  This mirrors the existing API
-- behavior (no auth required for /api/v1/locations/pin-codes/{pin}).
DROP POLICY IF EXISTS "Allow public read access on pincode_locations"
    ON pincode_locations;
CREATE POLICY "Allow public read access on pincode_locations"
    ON pincode_locations
    FOR SELECT
    TO anon, authenticated
    USING (true);

-- -----------------------------------------------------------------------------
-- 3. DENY-WRITE POLICY — anon + authenticated
-- -----------------------------------------------------------------------------
-- Prevent any write through PostgREST (which uses anon or authenticated role).
-- FastAPI (postgres role) is not affected.
DROP POLICY IF EXISTS "Deny all writes on pincode_locations from public"
    ON pincode_locations;
CREATE POLICY "Deny all writes on pincode_locations from public"
    ON pincode_locations
    FOR ALL
    TO anon, authenticated
    USING (false)
    WITH CHECK (false);

-- -----------------------------------------------------------------------------
-- 4. GRANT (Supabase-specific)
-- -----------------------------------------------------------------------------
-- Supabase's anon key maps to the `anon` PostgreSQL role.
-- Ensure the auth.users table and jwt_secret are configured in render.yaml.
-- The service_role (PostgREST) connects as `anon` by default.
--
-- FastAPI connects via postgresql+psycopg:// which uses the `postgres` role.
-- That role is NOT subject to RLS, so no additional config is needed for reads
-- via FastAPI endpoints.
--
-- For an additional defence-in-depth layer, create a dedicated read-only role
-- for FastAPI and configure PostgREST to use it instead of anon.  Uncomment
-- and run the block below if that is preferred:
--
-- CREATE ROLE farmate_readonly NOLOGIN;
-- GRANT SELECT ON pincode_locations TO farmate_readonly;
-- -- Then in render.yaml for PostgREST:
-- -- DB_SCHEMAS: api
-- -- DB_ANON_ROLE: farmate_readonly
-- GRANT USAGE ON SCHEMA public TO farmate_readonly;
-- GRANT SELECT ON ALL TABLES IN SCHEMA public TO farmate_readonly;
-- GRANT SELECT ON ALL SEQUENCES IN SCHEMA public TO farmate_readonly;
