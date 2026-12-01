-- Report the Junk community database. No IPs, user agents or header-derived identity are stored.

CREATE TABLE reports (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  install_id TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('call','text','email')),
  address TEXT NOT NULL,
  body TEXT,
  category TEXT,
  occurred_at TEXT,
  app_version TEXT,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_reports_install ON reports (install_id, address, kind, created_at);
CREATE INDEX idx_reports_address ON reports (address);

-- Aggregate maintained on write: blocklist and lookup never scan reports.
CREATE TABLE address_stats (
  address TEXT PRIMARY KEY,
  reports INTEGER NOT NULL,
  distinct_reporters INTEGER NOT NULL,
  first_reported_at INTEGER NOT NULL,
  last_reported_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX idx_stats_blocklist ON address_stats (distinct_reporters, address);
CREATE INDEX idx_stats_updated ON address_stats (updated_at);

CREATE TABLE protected_numbers (
  number TEXT PRIMARY KEY,
  note TEXT
);
INSERT INTO protected_numbers (number, note) VALUES
  ('911','emergency'),('988','suicide and crisis lifeline'),('411','directory'),('311','city services'),
  ('211','community services'),('511','traffic'),('611','carrier service'),('711','relay'),('811','call before you dig');

CREATE TABLE telemetry_events (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  install_id TEXT NOT NULL,
  name TEXT NOT NULL,
  at TEXT,
  props TEXT,
  app_version TEXT,
  os_version TEXT,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_telemetry_install ON telemetry_events (install_id);

-- One row per install per hour bucket (bucket = unix seconds / 3600).
CREATE TABLE rate_limits (
  install_id TEXT NOT NULL,
  bucket INTEGER NOT NULL,
  count INTEGER NOT NULL,
  PRIMARY KEY (install_id, bucket)
);
