-- Anonymous activity only. Presence hashes use a separate random client token
-- and a server-side HMAC key. Store the UTC day, never the token or a timestamp.
CREATE TABLE device_presence (
  token_hash TEXT PRIMARY KEY,
  last_seen_day INTEGER NOT NULL
) WITHOUT ROWID;
CREATE INDEX idx_device_presence_last_seen ON device_presence (last_seen_day);
