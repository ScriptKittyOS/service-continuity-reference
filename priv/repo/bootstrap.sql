-- SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
-- SPDX-License-Identifier: Apache-2.0

-- Only for this lab's dedicated, disposable cluster. Run as postgres on the
-- local socket. Safe to run again: roles keep their names, passwords are reset
-- from the files in $SC_SECRETS (default /run/sc, where the compose wrapper
-- puts them; without Docker, point it at your .lab folder) on every run.
\set ON_ERROR_STOP on
-- If a statement fails, keep it (and any password in it) out of the server log.
SET log_min_error_statement = panic;
SET password_encryption = 'scram-sha-256';
SELECT format('CREATE DATABASE %I', d) FROM (VALUES ('continuity_dev'), ('continuity_test')) v(d)
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname=d) \gexec
SELECT format('CREATE ROLE %I LOGIN', r)
FROM (VALUES ('sc_north'),('sc_south'),('sc_delivery'),('sc_counts')) v(r)
WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname=r) \gexec
-- The backtick command is only a file read; psql does not print it or its output.
\set north `cat "${SC_SECRETS:-/run/sc}/sc_north.pw"`
\set south `cat "${SC_SECRETS:-/run/sc}/sc_south.pw"`
\set delivery `cat "${SC_SECRETS:-/run/sc}/sc_delivery.pw"`
\set counts `cat "${SC_SECRETS:-/run/sc}/sc_counts.pw"`
ALTER ROLE sc_north PASSWORD :'north';
ALTER ROLE sc_south PASSWORD :'south';
ALTER ROLE sc_delivery PASSWORD :'delivery';
ALTER ROLE sc_counts PASSWORD :'counts';
\unset north
\unset south
\unset delivery
\unset counts
\connect continuity_dev
\ir migrate.sql
\connect continuity_test
\ir migrate.sql
