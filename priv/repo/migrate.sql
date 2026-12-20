-- SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
-- SPDX-License-Identifier: Apache-2.0

BEGIN;
SELECT pg_advisory_xact_lock(81204177);
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
CREATE TABLE IF NOT EXISTS continuity_migrations(version integer PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now());
SELECT NOT EXISTS(SELECT FROM continuity_migrations WHERE version=1) AS first_run \gset
\if :first_run
  \ir migrations/001_desk.sql
  INSERT INTO continuity_migrations(version) VALUES(1);
\endif
COMMIT;
