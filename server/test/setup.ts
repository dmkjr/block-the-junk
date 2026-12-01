import { applyD1Migrations } from "cloudflare:test";
import { env } from "cloudflare:workers";
import { beforeEach } from "vitest";

beforeEach(async () => {
  await applyD1Migrations(env.DB, env.TEST_MIGRATIONS as any);
  for (const t of ["reports", "address_stats", "telemetry_events", "rate_limits", "device_presence", "screening_sources", "ftc_screening_snapshot", "ftc_screening_candidates", "phone_reviews", "phone_review_events"]) await env.DB.exec(`DELETE FROM ${t}`);
});
