-- Multiple local reports within the dedupe window can share one server receipt.
CREATE TABLE IF NOT EXISTS report_receipts (
  install_id TEXT NOT NULL,
  client_report_id TEXT NOT NULL,
  report_id INTEGER NOT NULL REFERENCES reports(id) ON DELETE CASCADE,
  PRIMARY KEY (install_id, client_report_id)
);
CREATE INDEX IF NOT EXISTS idx_receipt_report ON report_receipts(report_id);
