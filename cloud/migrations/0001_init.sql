-- Ski sensor database (Cloudflare D1 / SQLite)
--
-- D1 holds DERIVED data only. R2 stays the source of truth:
-- every row here can be rebuilt from the files with POST /reindex.
--
-- Two levels, as in the app:
--   session = one recording day/folder   sessions/2026-12-19_10-30/
--   run     = one Start→Stop recording   raw/run_001_L.bin + run_001_R.bin + metadata/run_001.json

CREATE TABLE users (
  id          INTEGER PRIMARY KEY,
  name        TEXT NOT NULL,
  email       TEXT UNIQUE,
  created_at  TEXT NOT NULL DEFAULT (datetime('now'))
);

-- phones allowed to upload (phase 2: per-phone tokens instead of the single SYNC_TOKEN)
CREATE TABLE authorizations (
  id           INTEGER PRIMARY KEY,
  user_id      INTEGER NOT NULL REFERENCES users(id),
  label        TEXT NOT NULL,                 -- "Daniel's iPhone"
  token_hash   TEXT NOT NULL UNIQUE,          -- SHA-256 hex, never the token itself
  created_at   TEXT NOT NULL DEFAULT (datetime('now')),
  last_used_at TEXT,
  revoked_at   TEXT
);

-- physical sensors, identified by machine.unique_id()[:6]
CREATE TABLE devices (
  id               TEXT PRIMARY KEY,          -- hex, e.g. "a1b2c3d4e5f6"
  side             TEXT,                      -- L / R
  firmware_version INTEGER,
  format_version   INTEGER,
  sample_rate_hz   INTEGER,
  first_seen_at    TEXT NOT NULL DEFAULT (datetime('now')),
  last_seen_at     TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE sessions (
  id          TEXT PRIMARY KEY,               -- folder name: 2026-12-19_10-30
  user_id     INTEGER NOT NULL DEFAULT 1 REFERENCES users(id),
  started_at  TEXT NOT NULL                   -- from the folder name, phone local time
);

CREATE TABLE runs (
  id          TEXT PRIMARY KEY,               -- "2026-12-19_10-30/001"
  session_id  TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
  run_number  INTEGER NOT NULL,
  started_at  TEXT,                           -- UTC, phone clock at Start (.bin header)
  UNIQUE (session_id, run_number)
);

-- which sensors took part in which session
CREATE TABLE session_devices (
  session_id  TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
  device_id   TEXT NOT NULL REFERENCES devices(id),
  side        TEXT,
  PRIMARY KEY (session_id, device_id)
);

-- every object in R2 that has been ingested
CREATE TABLE recording_files (
  key          TEXT PRIMARY KEY,              -- R2 object key
  session_id   TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
  run_id       TEXT REFERENCES runs(id) ON DELETE CASCADE,
  device_id    TEXT REFERENCES devices(id),
  kind         TEXT NOT NULL CHECK (kind IN ('raw', 'metadata', 'gps')),
  side         TEXT,
  size_bytes   INTEGER NOT NULL,
  ingested_at  TEXT NOT NULL DEFAULT (datetime('now')),
  error        TEXT                           -- parse problem; NULL = fine
);

-- one row per raw file = run × sensor
CREATE TABLE session_statistics (
  file_key       TEXT PRIMARY KEY REFERENCES recording_files(key) ON DELETE CASCADE,
  run_id         TEXT NOT NULL REFERENCES runs(id) ON DELETE CASCADE,
  side           TEXT,
  file_version   INTEGER,
  rows           INTEGER NOT NULL,            -- samples
  packets        INTEGER NOT NULL,
  lost_packets   INTEGER NOT NULL,
  syncs          INTEGER NOT NULL,
  sync_delay_ms  REAL,                        -- best round trip; NULL = no sync
  duration_s     REAL NOT NULL
);

-- run labels from the app; start_s/end_s stay NULL until interval labels exist
CREATE TABLE labels (
  id           INTEGER PRIMARY KEY,
  run_id       TEXT NOT NULL REFERENCES runs(id) ON DELETE CASCADE,
  start_s      REAL,
  end_s        REAL,
  run_type     TEXT,
  feeling      INTEGER,
  snow         TEXT,
  terrain      TEXT,
  confidence   TEXT,
  notes        TEXT,
  labeled_at   TEXT,
  source_key   TEXT UNIQUE REFERENCES recording_files(key) ON DELETE CASCADE
);

-- filled once the app records GPS
CREATE TABLE gps_summary (
  run_id         TEXT PRIMARY KEY REFERENCES runs(id) ON DELETE CASCADE,
  distance_m     REAL,
  descent_m      REAL,
  ascent_m       REAL,
  max_speed_kmh  REAL,
  points         INTEGER
);

CREATE INDEX runs_session  ON runs(session_id);
CREATE INDEX stats_run     ON session_statistics(run_id);
CREATE INDEX labels_run    ON labels(run_id);
CREATE INDEX files_run     ON recording_files(run_id);

INSERT INTO users (id, name) VALUES (1, 'Daniel');