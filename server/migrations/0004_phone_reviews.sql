CREATE TABLE phone_reviews (
  number TEXT PRIMARY KEY,
  decision TEXT NOT NULL CHECK (decision IN ('approved', 'suppressed', 'reassigned', 'pending')),
  reviewed_at INTEGER NOT NULL
) WITHOUT ROWID;

CREATE INDEX idx_phone_reviews_decision ON phone_reviews (decision, reviewed_at DESC, number);

CREATE TABLE phone_review_events (
  id INTEGER PRIMARY KEY,
  number TEXT NOT NULL,
  decision TEXT NOT NULL CHECK (decision IN ('approved', 'suppressed', 'reassigned', 'pending')),
  reviewed_at INTEGER NOT NULL
);

CREATE TRIGGER phone_review_created AFTER INSERT ON phone_reviews BEGIN
  INSERT INTO phone_review_events (number, decision, reviewed_at)
  VALUES (NEW.number, NEW.decision, NEW.reviewed_at);
END;

CREATE TRIGGER phone_review_changed AFTER UPDATE ON phone_reviews
WHEN OLD.decision <> NEW.decision BEGIN
  INSERT INTO phone_review_events (number, decision, reviewed_at)
  VALUES (NEW.number, NEW.decision, NEW.reviewed_at);
END;
