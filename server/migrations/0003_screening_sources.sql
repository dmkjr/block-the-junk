CREATE TABLE screening_sources (
  source TEXT PRIMARY KEY CHECK (source IN ('fcc', 'ftc')),
  collected_at INTEGER NOT NULL,
  candidates_json TEXT NOT NULL CHECK (json_valid(candidates_json))
) WITHOUT ROWID;
