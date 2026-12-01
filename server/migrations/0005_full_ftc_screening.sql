CREATE TABLE ftc_screening_snapshot (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  collected_at INTEGER NOT NULL
);

CREATE TABLE ftc_screening_candidates (
  number TEXT PRIMARY KEY,
  reports INTEGER NOT NULL,
  last_seen INTEGER NOT NULL
) WITHOUT ROWID;

CREATE INDEX ftc_screening_repeat_reports
  ON ftc_screening_candidates (last_seen)
  WHERE reports >= 2;
