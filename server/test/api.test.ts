import { describe, expect, it, vi } from "vitest";
import { env } from "cloudflare:workers";
import worker, { runRetention } from "../src/index";
import { normalizeAddress, normalizeAny } from "../src/normalize";

const U = (n: number) => `00000000-0000-4000-8000-${String(n).padStart(12, "0")}`;
const call = (method: string, path: string, body?: unknown, raw?: string) =>
  worker.fetch(new Request("https://junk.test" + path, { method, body: raw ?? (body === undefined ? undefined : JSON.stringify(body)) }), env as any);
// wrangler.toml now carries SCREENING_ORIGIN for deploys; tests that exercise the D1
// fallback feed must run with the origin vars stripped, like prod configs without them.
const envNoOrigin = { ...env, SCREENING_ORIGIN: undefined, SCREENING_ORIGIN_TOKEN: undefined } as any;
const callNoOrigin = (method: string, path: string, body?: unknown, raw?: string) =>
  worker.fetch(new Request("https://junk.test" + path, { method, body: raw ?? (body === undefined ? undefined : JSON.stringify(body)) }), envNoOrigin);
const report = (n: number, address: string, kind = "call", extra: object = {}) =>
  call("POST", "/v1/reports", { install_id: U(n), kind, address, ...extra });
const confirm = (number: string, reviewedAt = Math.floor(Date.now() / 1000)) =>
  env.DB.prepare("INSERT INTO phone_reviews VALUES (?, 'approved', ?)").bind(number, reviewedAt).run();

async function blocklist(th?: string) {
  const envx = th === undefined ? env : { ...env, BLOCK_THRESHOLD: th };
  return (await (await worker.fetch(new Request("https://junk.test/v1/blocklist"), envx as any)).json()) as any;
}

describe("native iOS reporting", () => {
  it("serves the classification extension's Apple associated domain entry", async () => {
    const result = await call("GET", "/.well-known/apple-app-site-association");
    expect(result.status).toBe(200);
    expect(await result.json()).toEqual({
      classificationreport: { apps: ["37Y7346V62.net.sitekings.reportthejunk.native-report"] },
    });
  });

  it("acknowledges an iOS block request without ingesting evidence", async () => {
    const req = new Request("https://junk.test/v1/apple/classification-ack", {
      method: "POST",
      body: '{"synthetic":"test only"}',
    });
    const result = await worker.fetch(req, {} as any);
    expect(result.status).toBe(200);
    expect(await result.json()).toEqual({ ok: true });
    expect(req.bodyUsed).toBe(false);
    expect((await call("GET", "/v1/apple/classification-ack")).status).toBe(405);
  });
});

describe("normalization", () => {
  it("normalizes US numbers", () => {
    expect(normalizeAddress("call", "843-555-1234")).toBe("+18435551234");
    expect(normalizeAddress("call", "(843) 555.1234")).toBe("+18435551234");
    expect(normalizeAddress("text", "1 843 555 1234")).toBe("+18435551234");
    expect(normalizeAddress("call", "+1 (843) 555-1234")).toBe("+18435551234");
  });
  it("keeps 5-6 digit short codes", () => {
    expect(normalizeAddress("text", "12345")).toBe("12345");
    expect(normalizeAddress("text", "898-211")).toBe("898211");
  });
  it("lowercases emails and requires @ and domain dot", () => {
    expect(normalizeAddress("email", "  Spam@Example.COM ")).toBe("spam@example.com");
    for (const bad of ["a@b", "a@@b.com", "nope.com", "@x.com", "a b@x.com", ""]) expect(normalizeAddress("email", bad)).toBeNull();
  });
  it("rejects everything else", () => {
    for (const bad of ["1234", "1234567", "+442071234567", "abc", "843-555-123", "+12345", 5, null]) expect(normalizeAddress("call", bad)).toBeNull();
    expect(normalizeAddress("call", "spam@example.com")).toBeNull();
    expect(normalizeAddress("email", "8435551234")).toBeNull();
    expect(normalizeAddress("fax", "8435551234")).toBeNull();
    expect(normalizeAny("Spam@X.com")).toBe("spam@x.com");
  });
});

describe("POST /v1/reports", () => {
  it("accepts and normalizes", async () => {
    const r = await report(1, "843-555-1234", "call", { body: "hi", category: "scam", occurred_at: "2026-01-02T03:04:05Z", app_version: "1.0.0" });
    expect(r.status).toBe(200);
    expect(r.headers.get("content-type")).toContain("application/json");
    const j = (await r.json()) as any;
    expect(j).toMatchObject({ address: "+18435551234", kind: "call", reports: 1, distinct_reporters: 1 });
    expect(typeof j.id).toBe("number");
  });
  it("400s on bad input", async () => {
    expect((await call("POST", "/v1/reports", undefined, "{nope")).status).toBe(400);
    expect((await call("POST", "/v1/reports", [1])).status).toBe(400);
    expect((await call("POST", "/v1/reports", { install_id: "abc", kind: "call", address: "8435551234" })).status).toBe(400);
    // UUID v1, not v4
    expect((await call("POST", "/v1/reports", { install_id: "00000000-0000-1000-8000-000000000001", kind: "call", address: "8435551234" })).status).toBe(400);
    expect((await report(1, "8435551234", "fax")).status).toBe(400);
    expect((await report(1, "")).status).toBe(400);
    expect((await report(1, "12")).status).toBe(400);
    expect((await report(1, "8435551234", "call", { body: "x".repeat(4001) })).status).toBe(400);
    expect((await report(1, "8435551234", "call", { body: "x".repeat(4000) })).status).toBe(200);
    expect((await report(1, "8435551234", "call", { category: "nope" })).status).toBe(400);
    expect((await report(1, "8435551234", "call", { occurred_at: "yesterday" })).status).toBe(400);
    const e = (await (await report(1, "")).json()) as any;
    expect(typeof e.error).toBe("string");
  });
  it("dedupes same install+address+kind within 10 minutes", async () => {
    const a = (await (await report(1, "843-555-1234")).json()) as any;
    const b = (await (await report(1, "+18435551234")).json()) as any;
    expect(b.id).toBe(a.id);
    expect(b.reports).toBe(1);
    // different kind is not a dupe
    const c = (await (await report(1, "8435551234", "text")).json()) as any;
    expect(c.id).not.toBe(a.id);
    // after the window it counts again
    await env.DB.prepare("UPDATE reports SET created_at = created_at - 700").run();
    const d = (await (await report(1, "8435551234")).json()) as any;
    expect(d.id).not.toBe(a.id);
    expect(d.reports).toBe(3);
    expect(d.distinct_reporters).toBe(1);
  });
  it("keeps one receipt across concurrent retries and distinct keys in the short dedupe window", async () => {
    const send = (n: number, key: number, phone = "8435550123") =>
      report(n, phone, "call", { client_report_id: U(key) });
    const [a, b] = await Promise.all([send(1, 7), send(1, 7)]);
    const first = await a.json<{id: number}>();
    expect(first.id).toBeGreaterThan(0);
    expect(await b.json()).toMatchObject({id: first.id, reports: 1});
    expect(await (await send(1, 8)).json()).toMatchObject({id: first.id});
    await env.DB.prepare("UPDATE reports SET created_at = created_at - 700").run();
    for (const key of [7, 8]) expect(await (await send(1, key)).json()).toMatchObject({id: first.id, reports: 1});
    expect((await send(1, 7, "8435550124")).status).toBe(409);
    expect(await (await send(2, 7)).json()).toMatchObject({reports: 2, distinct_reporters: 2});
    expect((await report(1, "8435550123", "call", {client_report_id: "bad"})).status).toBe(400);
    expect((await call("DELETE", "/v1/installs/" + U(1))).status).toBe(200);
    expect(await env.DB.prepare("SELECT COUNT(*) n FROM report_receipts WHERE install_id = ?").bind(U(1)).first("n")).toBe(0);
  });
  it("rate limits at 60 per install per hour", async () => {
    for (let i = 0; i < 60; i++) expect((await report(1, `+1843555${String(1000 + i)}`)).status).toBe(200);
    const r = await report(1, "+18005550199");
    expect(r.status).toBe(429);
    // another install is unaffected
    expect((await report(2, "+18005550199")).status).toBe(200);
    // dedupe hits do not consume quota but are still allowed
    expect((await report(1, "+18435551000")).status).toBe(200);
  });
});

describe("blocklist", () => {
  it("requires threshold distinct installs and ignores repeats from one install", async () => {
    await report(1, "8435551234");
    await report(2, "8435551234");
    await env.DB.prepare("UPDATE reports SET created_at = created_at - 700").run();
    await report(2, "8435551234");
    expect((await blocklist()).numbers).toEqual([]);
    await report(3, "8435551234", "text");
    expect((await blocklist()).numbers).toEqual([]);
    expect(await (await callNoOrigin("GET", "/v1/screening/labels")).json()).toMatchObject({ numbers: ["+18435551234"] });
    await confirm("+18435551234");
    const b = await blocklist("3");
    expect(b).toMatchObject({ policy: "confirmed", threshold: 3, count: 1, numbers: ["+18435551234"] });
    expect(typeof b.generated_at).toBe("number");
    const r = await call("GET", "/v1/blocklist");
    expect(r.headers.get("cache-control")).toBe("public, max-age=900");
  });
  it("is sorted ascending and excludes emails, short codes and protected numbers", async () => {
    for (const a of ["+18005550000", "+12125550000", "+14045550000"]) for (const n of [1, 2, 3]) await report(n, a);
    for (const n of [1, 2, 3]) {
      await report(n, "12345", "text");
      await report(n, "spam@example.com", "email");
    }
    // protected table entry in +1 form
    for (const n of [1, 2, 3]) await report(n, "+15555550100");
    await env.DB.prepare("INSERT INTO protected_numbers (number, note) VALUES ('+15555550100', 'test')").run();
    for (const number of ["+18005550000", "+12125550000", "+14045550000", "+15555550100"]) await confirm(number);
    expect((await blocklist()).numbers).toEqual(["+12125550000", "+14045550000", "+18005550000"]);
  });
  it("supports since", async () => {
    for (const n of [1, 2, 3]) await report(n, "8435551234");
    const reviewedAt = Math.floor(Date.now() / 1000);
    await env.DB.prepare("UPDATE address_stats SET updated_at = 1").run();
    await confirm("+18435551234", reviewedAt);
    expect((await (await call("GET", "/v1/blocklist?since=9999999999")).json() as any).numbers).toEqual([]);
    expect((await (await call("GET", "/v1/blocklist?since=" + reviewedAt)).json() as any).count).toBe(1);
    expect((await call("GET", "/v1/blocklist?since=abc")).status).toBe(400);
  });
  it("seeds protected numbers", async () => {
    const r = await env.DB.prepare("SELECT number FROM protected_numbers").all<{ number: string }>();
    expect(r.results.map((x) => x.number)).toEqual(expect.arrayContaining(["911", "988", "411", "311", "211", "511", "611", "711", "811"]));
  });
  it("honors BLOCK_THRESHOLD below three and above the corroborator count", async () => {
    for (const n of [1, 2, 3]) await report(n, "8435551234");
    await confirm("+18435551234");
    const low = await worker.fetch(new Request("https://junk.test/v1/blocklist"), { DB: env.DB, BLOCK_THRESHOLD: "2" });
    expect(await low.json()).toMatchObject({ threshold: 2, count: 1, numbers: ["+18435551234"] });
    const high = await worker.fetch(new Request("https://junk.test/v1/blocklist"), { DB: env.DB, BLOCK_THRESHOLD: "4" });
    expect(await high.json()).toMatchObject({ threshold: 4, numbers: [] });
  });
});

describe("GET /v1/lookup", () => {
  it("returns stats, zeros for unknown, and 400 for bad input", async () => {
    for (const n of [1, 2, 3]) await report(n, "843-555-1234");
    await confirm("+18435551234");
    const j = (await (await call("GET", "/v1/lookup?address=%28843%29%20555-1234")).json()) as any;
    expect(j).toMatchObject({ address: "+18435551234", reports: 3, distinct_reporters: 3, blocked: true });
    expect(new Date(j.first_reported_at).toISOString()).toBe(j.first_reported_at);
    const u = (await (await call("GET", "/v1/lookup?address=8005550000")).json()) as any;
    expect(u).toMatchObject({ address: "+18005550000", reports: 0, distinct_reporters: 0, blocked: false });
    expect((await call("GET", "/v1/lookup?address=zz")).status).toBe(400);
    expect((await call("GET", "/v1/lookup")).status).toBe(400);
  });
  it("never reports short codes as blocked", async () => {
    for (const n of [1, 2, 3, 4]) await report(n, "12345", "text");
    const j = (await (await call("GET", "/v1/lookup?address=12345")).json()) as any;
    expect(j).toMatchObject({ reports: 4, distinct_reporters: 4, blocked: false });
  });
});

describe("POST /v1/telemetry", () => {
  const ev = (name: string, props?: unknown) => ({ name, at: "2026-01-01T00:00:00Z", props });
  const post = (events: unknown[], install_id = U(1)) => call("POST", "/v1/telemetry", { install_id, app_version: "1.0.0", os_version: "26.1", events });
  it("accepts allowlisted events and silently drops unknown", async () => {
    const r = await post([ev("app_open"), ev("report_saved", { kind: "call" }), ev("evil_event"), { nope: 1 }]);
    expect(await r.json()).toEqual({ accepted: 2 });
    const n = await env.DB.prepare("SELECT COUNT(*) AS n FROM telemetry_events").first<{ n: number }>();
    expect(n!.n).toBe(2);
  });
  it("enforces props limits by dropping the event", async () => {
    const nine = Object.fromEntries(Array.from({ length: 9 }, (_, i) => [`k${i}`, "v"]));
    const eight = Object.fromEntries(Array.from({ length: 8 }, (_, i) => [`k${i}`, "v"]));
    const r = await post([ev("error", nine), ev("error", { a: "x".repeat(65) }), ev("error", { a: 1 }), ev("error", { a: "x".repeat(64) }), ev("error", eight)]);
    expect(await r.json()).toEqual({ accepted: 2 });
  });
  it("limits to 50 events and validates install_id and JSON", async () => {
    expect((await post(Array.from({ length: 50 }, () => ev("app_open")))).status).toBe(200);
    expect((await post(Array.from({ length: 51 }, () => ev("app_open")))).status).toBe(400);
    expect((await post([ev("app_open")], "bad")).status).toBe(400);
    expect((await call("POST", "/v1/telemetry", undefined, "x")).status).toBe(400);
    expect((await call("POST", "/v1/telemetry", { install_id: U(1) })).status).toBe(400);
  });
});

describe("DELETE /v1/installs/{id}", () => {
  it("deletes data and recomputes aggregates", async () => {
    for (const n of [1, 2, 3]) await report(n, "8435551234");
    await confirm("+18435551234");
    await report(1, "8005550000");
    await call("POST", "/v1/telemetry", { install_id: U(1), events: [{ name: "app_open" }, { name: "app_open" }] });
    expect((await blocklist("3")).numbers).toEqual(["+18435551234"]);

    const r = await call("DELETE", `/v1/installs/${U(1)}`);
    expect(r.status).toBe(200);
    expect(await r.json()).toEqual({ deleted: { reports: 2, telemetry: 2 } });
    expect((await blocklist("3")).numbers).toEqual([]);
    const j = (await (await worker.fetch(new Request("https://junk.test/v1/lookup?address=8435551234"), { ...env, BLOCK_THRESHOLD: "3" } as any)).json()) as any;
    expect(j).toMatchObject({ reports: 2, distinct_reporters: 2, blocked: false });
    // address with no remaining reports disappears from stats
    const k = (await (await call("GET", "/v1/lookup?address=8005550000")).json()) as any;
    expect(k.reports).toBe(0);
    expect(await call("DELETE", "/v1/installs/not-a-uuid").then((x) => x.status)).toBe(400);
    expect(await (await call("DELETE", `/v1/installs/${U(9)}`)).json()).toEqual({ deleted: { reports: 0, telemetry: 0 } });
  });
});

describe("retention cron", () => {
  it("deletes telemetry older than 395 days and stale rate-limit rows", async () => {
    await call("POST", "/v1/telemetry", { install_id: U(1), events: [{ name: "app_open" }, { name: "app_open" }, { name: "error" }] });
    const t = Math.floor(Date.now() / 1000);
    await env.DB.prepare("UPDATE telemetry_events SET created_at = ? WHERE id = (SELECT MIN(id) FROM telemetry_events)").bind(t - 396 * 86400).run();
    await env.DB.prepare("UPDATE telemetry_events SET created_at = ? WHERE id = (SELECT MAX(id) FROM telemetry_events)").bind(t - 394 * 86400).run();
    await report(1, "8435551234");
    await env.DB.prepare("INSERT INTO rate_limits (install_id, bucket, count) VALUES (?, ?, 5)").bind(U(2), Math.floor(t / 3600) - 10).run();
    expect(await runRetention(env, t)).toEqual({ telemetry: 1, rate_limits: 1, device_presence: 0 });
    const n = await env.DB.prepare("SELECT (SELECT COUNT(*) FROM telemetry_events) AS t, (SELECT COUNT(*) FROM rate_limits) AS r, (SELECT COUNT(*) FROM reports) AS p").first<any>();
    expect(n).toEqual({ t: 2, r: 1, p: 1 });
  });
  it("is wired as the scheduled handler", async () => {
    await call("POST", "/v1/telemetry", { install_id: U(1), events: [{ name: "app_open" }] });
    await env.DB.prepare("UPDATE telemetry_events SET created_at = 1").run();
    const waits: Promise<unknown>[] = [];
    await worker.scheduled!({} as any, env as any, { waitUntil: (p: Promise<unknown>) => waits.push(p) } as any);
    await Promise.all(waits);
    expect((await env.DB.prepare("SELECT COUNT(*) AS n FROM telemetry_events").first<any>()).n).toBe(0);
  });
});

describe("routing and health", () => {
  it("health", async () => {
    const r = await call("GET", "/health");
    expect(r.status).toBe(200);
    expect(await r.json()).toEqual({ ok: true, db: true });
  });
  it("404 and 405", async () => {
    expect((await call("GET", "/nope")).status).toBe(404);
    expect((await call("GET", "/v1/reports")).status).toBe(405);
    expect((await call("POST", "/v1/blocklist")).status).toBe(405);
    expect((await call("POST", "/health")).status).toBe(405);
    expect((await call("GET", `/v1/installs/${U(1)}`)).status).toBe(405);
    const r = await call("GET", "/nope");
    expect(((await r.json()) as any).error).toBeTruthy();
  });
  it("stores no network identity columns", async () => {
    const cols = await env.DB.prepare("SELECT group_concat(name) AS c FROM pragma_table_info('reports')").first<{ c: string }>();
    expect(cols!.c).not.toMatch(/ip|agent|header/i);
  });
});

describe("approved public feed and private dashboard", () => {
  const get = (path: string, config: { PUBLIC_FEED_NUMBERS?: string; DASHBOARD_TOKEN?: string } = {}, authorization?: string) =>
    worker.fetch(new Request("https://junk.test" + path, {
      headers: authorization ? { Authorization: authorization } : undefined,
    }), { DB: env.DB, ...config });

  it("exports the full confirmed list including zero, independently of legacy community approvals", async () => {
    const config = { DB: env.DB, PUBLIC_FEED_NUMBERS: "+18435550180", BLOCK_THRESHOLD: "3" };
    const read = async (path: string, count: number) => {
      const response = await worker.fetch(new Request("https://junk.test/v1/public/" + path, {
        headers: { Origin: "https://blockthejunk.com" },
      }), config);
      expect(response.status).toBe(200);
      expect(response.headers.get("Access-Control-Allow-Origin")).toBe("*");
      expect(response.headers.get("Access-Control-Expose-Headers")).toBe("X-Count");
      expect(response.headers.get("X-Count")).toBe(String(count));
      return response;
    };
    const check = async (expected: string[], community: number) => {
      const full = await blocklist("3");
      expect(full.numbers).toEqual(expected);
      expect(await (await read("confirmed-count?since=9999999999", expected.length)).json())
        .toEqual({ count: full.numbers.length });
      const text = await read("confirmed.txt?since=9999999999", expected.length);
      expect(text.headers.get("Content-Type")).toContain("text/plain");
      expect(await text.text()).toBe(expected.map(number => number + "\n").join(""));
      expect(await (await read("feed-status", community)).json()).toEqual({ count: community, minimum_reporters: 3 });
    };
    await check([], 0);
    for (let n = 1; n <= 3; n++) {
      for (const number of ["8435550180", "8435550182", "8435550181"]) await report(n, number);
    }
    await check([], 1);
    await confirm("+18435550182");
    await confirm("+18435550181");
    await check(["+18435550181", "+18435550182"], 3);
    for (const path of ["confirmed-count", "confirmed.txt"]) {
      expect((await call("POST", "/v1/public/" + path)).status).toBe(405);
    }
  });

  it("exports only eligible, explicitly approved numbers and never returns report content", async () => {
    for (let n = 1; n <= 3; n++) {
      await report(n, "8435550180", "call", { body: "Private message" });
      await report(n, "8435550181");
    }
    await report(1, "8435550182");
    const options = { PUBLIC_FEED_NUMBERS: "+18435550180,+18435550182,private@example.com" };
    const response = await get("/v1/public/blocklist.csv", options);
    expect(response.headers.get("Content-Type")).toContain("text/csv");
    expect(await response.text()).toBe("phone_number,report_count,distinct_installations\n+18435550180,3,3\n");
    expect(await (await get("/v1/public/feed-status", options)).json()).toEqual({ count: 1, minimum_reporters: 3 });
    expect(await (await get("/v1/public/blocklist.csv")).text()).toBe("phone_number,report_count,distinct_installations\n");
  });

  it("separates corroboration from review and excludes suppressed or protected numbers", async () => {
    for (const phone of ["8435550180", "8435550181", "8435550182", "8435550183", "12345"]) {
      for (const n of [1, 2, 3]) await report(n, phone);
    }
    await confirm("+18435550180");
    await env.DB.prepare("INSERT INTO phone_reviews VALUES (?, 'suppressed', 1)").bind("+18435550181").run();
    await env.DB.prepare("INSERT INTO protected_numbers VALUES (?, 'test')").bind("+18435550182").run();
    const response = await get("/v1/admin/overview", {DASHBOARD_TOKEN: "test-token"}, "Bearer test-token");
    await env.DB.prepare("DELETE FROM protected_numbers WHERE number = ? AND note = 'test'").bind("+18435550182").run();
    expect(await response.json()).toMatchObject({
      community_numbers: { minimum_installations: 3, below_threshold: 0, awaiting_review: 1, confirmed: 1 },
      community_blocklist_size: 1,
    });
  });
  it("requires the dashboard token and returns aggregate data without identifiers", async () => {
    await report(1, "8435550180");
    const setup = await call("POST", "/v1/telemetry", {
      install_id: U(2), events: [
        { name: "agency_filing_recorded", props: { destination: "fcc", receipt: "agency_confirmed" } },
        { name: "agency_filing_recorded", props: { destination: "bad", receipt: "agency_confirmed" } },
      ],
    });
    expect(await setup.json()).toEqual({ accepted: 1 });
    const options = { DASHBOARD_TOKEN: "test-token" };
    expect((await get("/v1/admin/overview")).status).toBe(503);
    expect((await get("/v1/admin/overview", options, "Bearer bad")).status).toBe(401);
    const response = await get("/v1/admin/overview", options, "Bearer test-token");
    expect(response.headers.get("Cache-Control")).toBe("no-store");
    const body = await response.json();
    expect(body).toMatchObject({
      active_installations_30d: null,
      reported_senders: 1,
      community_numbers: { minimum_installations: 3, below_threshold: 1, awaiting_review: 0, confirmed: 0 },
      community_submissions: [{ kind: "call", count: 1 }],
      agency_filings: [{ destination: "fcc", receipt: "agency_confirmed", count: 1 }],
    });
    expect(JSON.stringify(body)).not.toMatch(/8435550180|00000000-/);
  });
});

describe("anonymous active installation count", () => {
  const key = "test-only-device-count-key";
  const config = { DB: env.DB, DASHBOARD_TOKEN: "test-overview-key", DEVICE_COUNT_HMAC_KEY: key };
  const presence = (method: "POST" | "DELETE", body: Record<string, string>) =>
    worker.fetch(new Request("https://junk.test/v1/device-presence", {
      method, body: JSON.stringify(body),
    }), config);
  const count = async () => {
    const result = await worker.fetch(new Request("https://junk.test/v1/admin/overview", {
      headers: { Authorization: "Bearer test-overview-key" },
    }), config);
    const overview = await result.json() as { active_installations_30d: number };
    return overview.active_installations_30d;
  };

  it("deduplicates random tokens, stores only a keyed hash and UTC day, and supports removal", async () => {
    await report(8, "+18435550180");
    expect(await count()).toBe(0);

    const token = "c43bded5-7685-47f8-9db6-f8b62b787300";
    expect((await presence("POST", { token, email: "unwanted@example.com" })).status).toBe(400);
    expect((await presence("POST", { token })).status).toBe(200);
    expect((await presence("POST", { token: token.toUpperCase() })).status).toBe(200);
    expect((await presence("POST", { token: U(2) })).status).toBe(200);
    expect(await count()).toBe(2);
    const rows = await env.DB.prepare("SELECT * FROM device_presence").all<{
      token_hash: string; last_seen_day: number;
    }>();
    expect(rows.results).toHaveLength(2);
    const message = new TextEncoder().encode("device-presence:v1:" + token);
    const secret = await crypto.subtle.importKey("raw", new TextEncoder().encode(key), {
      name: "HMAC", hash: "SHA-256",
    }, false, ["sign"]);
    const expected = Array.from(new Uint8Array(await crypto.subtle.sign("HMAC", secret, message)),
      byte => byte.toString(16).padStart(2, "0")).join("");
    expect(rows.results).toContainEqual({
      token_hash: expected,
      last_seen_day: Math.floor(Date.now() / 86400000),
    });
    expect(JSON.stringify(rows.results)).not.toContain(token);
    expect((await presence("DELETE", { token })).status).toBe(200);
    expect(await count()).toBe(1);
  });

  it("ignores and prunes entries outside the 30-day window", async () => {
    const now = Math.floor(Date.now() / 1000);
    const today = Math.floor(now / 86400);
    for (const [hash, days] of [["a".repeat(64), 29], ["b".repeat(64), 30]] as const) {
      await env.DB.prepare("INSERT INTO device_presence VALUES (?, ?)").bind(hash, today - days).run();
    }
    expect(await count()).toBe(1);
    const expired = await runRetention(env, now);
    expect(expired.device_presence).toBe(1);
    expect((await env.DB.prepare("SELECT token_hash FROM device_presence").all()).results).toEqual([
      { token_hash: "a".repeat(64) },
    ]);
  });
});

describe("public and mobile phone directory", () => {
  const config = { DB: env.DB, PUBLIC_FEED_NUMBERS: "+18435550180,+18435550181,+18435550183" };
  const publicSearch = (q: string, origin = "https://blockthejunk.com") => worker.fetch(new Request(
    "https://junk.test/v1/public/phone-search?q=" + encodeURIComponent(q),
    { headers: { Origin: origin } },
  ), config);
  const mobile = (install_id: string, mode: string, q = "") => worker.fetch(new Request(
    "https://junk.test/v1/mobile/phone-directory", {
      method: "POST", body: JSON.stringify({ install_id, mode, q }),
    },
  ), config);

  async function corroborate(number: string) {
    for (const n of [1, 2, 3]) await report(n, number, "call", { body: "Private note" });
  }

  it("searches by prefix or full formatted number and shares the CSV approval boundary", async () => {
    await corroborate("+18435550180");
    await corroborate("+18435550182");
    await report(1, "+18435550181");
    const response = await publicSearch("843");
    expect(response.headers.get("Access-Control-Allow-Origin")).toBe("https://blockthejunk.com");
    const expected = [{ address: "+18435550180", reports: 3, distinct_reporters: 3 }];
    expect(await response.json()).toEqual({ results: expected, truncated: false });
    expect(await (await publicSearch("+1 (843) 555-0180")).json()).toEqual({ results: expected, truncated: false });
    expect(await (await publicSearch("8435550182")).json()).toEqual({ results: [], truncated: false });
    expect((await publicSearch("84")).status).toBe(400);
  });

  it("supports the exact DelfinIQ staging origin without granting access to other staging sites", async () => {
    const origin = "https://block-the-junk.site-kings.com";
    const response = await publicSearch("843", origin);
    expect(response.status).toBe(200);
    expect(response.headers.get("Access-Control-Allow-Origin")).toBe(origin);
    expect(response.headers.get("Access-Control-Allow-Credentials")).toBeNull();
    expect(response.headers.get("Vary")).toBe("Origin");
    expect((await publicSearch("843", "https://another-site.site-kings.com"))
      .headers.get("Access-Control-Allow-Origin")).toBeNull();
  });

  it("caps broad prefixes at 25 matches and asks the client to narrow the query", async () => {
    const numbers = Array.from({ length: 27 }, (_, i) => "+184355502" + String(i).padStart(2, "0"));
    await env.DB.batch(numbers.map(number => env.DB.prepare(
      "INSERT INTO address_stats VALUES (?, 3, 3, 1, 1, 1)",
    ).bind(number)));
    const response = await worker.fetch(new Request("https://junk.test/v1/public/phone-search?q=843"), {
      DB: env.DB, PUBLIC_FEED_NUMBERS: numbers.join(","),
    });
    const result = await response.json() as { results: { address: string }[]; truncated: boolean };
    expect(result.truncated).toBe(true);
    expect(result.results.map(entry => entry.address)).toEqual(numbers.slice(0, 25));
  });

  it("allows a full number check without contribution and keeps profile and prefix search restricted", async () => {
    await corroborate("+18435550180");
    await corroborate("+18435550182");
    const exact = await mobile(U(40), "reverse", "8435550180");
    expect(exact.headers.get("cache-control")).toBe("no-store");
    expect(await exact.json()).toEqual({
      validated: 0, required: 0, truncated: false,
      results: [{ address: "+18435550180", reports: 3, distinct_reporters: 3 }],
    });
    expect((await mobile(U(40), "reverse", "843")).status).toBe(400);
    expect(await (await mobile(U(40), "reverse", "8435550182")).json()).toMatchObject({results: []});
    expect(await (await mobile(U(40), "search", "843")).json()).toMatchObject({required: 3, results: []});
  });

  it("checks access on every search and counts only distinct corroborated numbers", async () => {
    await corroborate("+18435550180");
    await report(1, "+18435550180", "text");
    await corroborate("+18435550182");
    await report(1, "+18435550181");
    expect(await (await mobile(U(1), "search", "843")).json()).toEqual({
      validated: 2, required: 3, results: [], truncated: false,
    });
    await corroborate("+18435550183");
    expect(await (await mobile(U(1), "access")).json()).toMatchObject({ validated: 3, required: 3 });
    const reverse = await mobile(U(1), "reverse", "(843) 555-0180");
    expect(reverse.headers.get("Cache-Control")).toBe("no-store");
    expect(await reverse.json()).toMatchObject({
      results: [{ address: "+18435550180", reports: 4, distinct_reporters: 3 }],
      profile: { sources: [{ kind: "call", count: 3 }, { kind: "text", count: 1 }] },
    });
    expect((await mobile(U(1), "reverse", "843")).status).toBe(400);
    await call("DELETE", "/v1/installs/" + U(3));
    expect(await (await mobile(U(1), "search", "843")).json()).toMatchObject({ validated: 0, results: [] });
  });
});

describe("DelfinIQ screening origin", () => {
  const origin = "https://blockthejunk.test/_screening/index.php";
  const config = { DB: env.DB, SCREENING_ORIGIN: origin, SCREENING_ORIGIN_TOKEN: "origin-test-token" };
  const labelPath = "https://junk.test/v1/screening/labels";
  const csvPath = "https://junk.test/v1/public/screening.csv";

  it("serves the public CSV row count to web pages using the same cached feed", async () => {
    const csv = "phone_number,community_report_count,community_distinct_installations,fcc_report_count,ftc_report_count\r\n" +
      "+18435550180,0,0,3,0\r\n+18435550181,0,0,0,4\r\n";
    const fetchOrigin = vi.fn(async () => new Response(csv, {
      headers: { "Content-Type": "text/csv", "X-Screening-Max-Age": "30" },
    }));
    vi.stubGlobal("fetch", fetchOrigin);
    try {
      const exported = await worker.fetch(new Request(csvPath), config);
      expect(await exported.text()).toBe(csv);
      const count = await worker.fetch(new Request("https://junk.test/v1/public/screening-count", {
        headers: { Origin: "https://blockthejunk.com" },
      }), config);
      expect(count.status).toBe(200);
      expect(count.headers.get("Access-Control-Allow-Origin")).toBe("*");
      expect(count.headers.get("Cache-Control")).toMatch(/^public, max-age=\d+$/);
      expect(await count.json()).toEqual({ count: 2 });
      expect(fetchOrigin).toHaveBeenCalledTimes(1);
    } finally {
      await (caches as CacheStorage & { default: Cache }).default.delete(csvPath);
      vi.unstubAllGlobals();
    }
  });

  it("preserves both public URLs and forwards current exclusions and community data", async () => {
    const timestamp = Math.floor(Date.now() / 1000);
    const communityNumber = "+18435550180";
    const suppressed = "+18435550181";
    for (let reporter = 1; reporter <= 3; reporter++) await report(reporter, communityNumber);
    await confirm(communityNumber, timestamp);
    await env.DB.prepare("INSERT INTO phone_reviews VALUES (?, 'suppressed', ?)").bind(suppressed, timestamp).run();
    const fetchOrigin = vi.fn(async (request: Request) => {
      const body = await request.json() as { mode: string; excluded: string[]; community: [string, number, number?][] };
      expect(request).toBeInstanceOf(Request);
      expect(request.url).toBe(origin);
      expect(request.headers.get("X-Screening-Key")).toBe("origin-test-token");
      expect(request.redirect).toBe("manual");
      expect(body.excluded).toContain(suppressed);
      if (body.mode === "csv") {
        expect(body.community).toEqual([[communityNumber, 3, 3]]);
        return new Response("csv body\n", {
          headers: { "Content-Type": "text/csv; charset=utf-8", "X-Screening-Max-Age": "4" },
        });
      }
      expect(body.community[0][0]).toBe(communityNumber);
      expect(typeof body.community[0][1]).toBe("number");
      return new Response(JSON.stringify({ numbers: [communityNumber], expires_at: timestamp + 4 }), {
        headers: { "Content-Type": "application/json", "X-Screening-Max-Age": "4" },
      });
    });
    vi.stubGlobal("fetch", fetchOrigin);
    try {
      const labels = await worker.fetch(new Request(labelPath), config);
      expect(labels.headers.get("Cache-Control")).toBe("public, max-age=4");
      expect(await labels.json()).toEqual({ numbers: [communityNumber], expires_at: timestamp + 4 });
      const csv = await worker.fetch(new Request(csvPath), config);
      expect(await csv.text()).toBe("csv body\n");
      const cached = await worker.fetch(new Request(labelPath + "?cache-buster=1"), config);
      expect(await cached.json()).toEqual({ numbers: [communityNumber], expires_at: timestamp + 4 });
      expect(fetchOrigin).toHaveBeenCalledTimes(2);
    } finally {
      const cache = (caches as CacheStorage & { default: Cache }).default;
      await Promise.all([cache.delete(labelPath), cache.delete(csvPath)]);
      vi.unstubAllGlobals();
    }
  });

  it("keeps the short expiry when the edge rewrites a cached response and never serves past it", async () => {
    const cache = (caches as CacheStorage & { default: Cache }).default;
    const entry = (until: number) => Response.json({ numbers: ["cached"] }, {
      headers: { "Cache-Control": "public, max-age=14400", "X-Screening-Cached-Until": String(until) },
    });
    vi.stubGlobal("fetch", vi.fn(async () => Response.json({ numbers: [], expires_at: Math.floor(Date.now() / 1000) + 600 }, {
      headers: { "X-Screening-Max-Age": "300" },
    })));
    try {
      await cache.put(labelPath, entry(Date.now() + 10_000));
      const hit = await worker.fetch(new Request(labelPath), config);
      expect(await hit.json()).toEqual({ numbers: ["cached"] });
      const age = Number(hit.headers.get("Cache-Control")?.match(/^public, max-age=(\d+)$/)?.[1]);
      expect(age).toBeGreaterThan(0);
      expect(age).toBeLessThanOrEqual(10);
      expect(hit.headers.get("X-Screening-Cached-Until")).toBeNull();
      await cache.put(labelPath, entry(Date.now() - 1));
      const expired = await worker.fetch(new Request(labelPath), config);
      expect((await expired.json() as { numbers: string[] }).numbers).not.toContain("cached");
      expect(expired.headers.get("X-Screening-Cached-Until")).toBeNull();
    } finally {
      await cache.delete(labelPath);
      vi.unstubAllGlobals();
    }
  });

  it("returns unavailable when the configured origin cannot supply a valid feed", async () => {
    const fetchOrigin = vi.fn(async () => Response.redirect("https://untrusted.test/", 302));
    vi.stubGlobal("fetch", fetchOrigin);
    try {
      const labels = await worker.fetch(new Request(labelPath), config);
      expect(labels.status).toBe(503);
      expect(labels.headers.get("Cache-Control")).toBe("no-store");
      expect((await worker.fetch(new Request(csvPath), { ...config, SCREENING_ORIGIN: "http://origin.test" })).status).toBe(503);
      expect(fetchOrigin).toHaveBeenCalledTimes(1);
    } finally {
      vi.unstubAllGlobals();
    }
  });
});

describe("external screening snapshots", () => {
  const config = { DB: env.DB, SCREENING_IMPORT_TOKEN: "screening-test-token" };
  const timestamp = () => Math.floor(Date.now() / 1000);
  const importSnapshot = (source: string, collectedAt: number, candidates: unknown[], auth = true) =>
    worker.fetch(new Request("https://junk.test/v1/admin/screening/snapshot", {
      method: "POST",
      body: JSON.stringify({ source, collected_at: collectedAt, candidates }),
      headers: auth ? { Authorization: "Bearer screening-test-token" } : undefined,
    }), config);
  const candidate = (number: string, reports: number, lastSeen: number) => ({ number, reports, last_seen: lastSeen });

  it("authenticates writes and keeps complaint-only matches out of block and public CSV", async () => {
    const now = timestamp();
    const shared = "+18435550182";
    const onlyFCC = "+18435550183";
    expect((await importSnapshot("fcc", now, [], false)).status).toBe(401);
    expect((await importSnapshot("fcc", now, [candidate("911", 10, now)])).status).toBe(400);
    expect((await importSnapshot("fcc", now, [candidate(shared, 1, now), candidate(onlyFCC, 1, now)])).status).toBe(200);
    expect((await importSnapshot("ftc", now, [candidate(shared, 1, now)])).status).toBe(200);
    const response = await worker.fetch(new Request("https://junk.test/v1/screening/labels"), config);
    expect(await response.json()).toMatchObject({ numbers: [shared] });
    expect((await blocklist()).numbers).not.toContain(shared);
    expect(await (await call("GET", "/v1/public/blocklist.csv")).text()).not.toContain(shared);
  });

  it("accepts a full 10,000 number snapshot and rejects a larger one", async () => {
    const now = timestamp();
    const many = (count: number) => Array.from({ length: count }, (_, i) =>
      candidate("+1843" + String(2_000_000 + i), 2, now));
    expect((await importSnapshot("ftc", now, many(10_000))).status).toBe(200);
    const labels = await worker.fetch(new Request("https://junk.test/v1/screening/labels"), config);
    expect(((await labels.json()) as any).numbers).toHaveLength(10_000);
    expect((await importSnapshot("ftc", now, many(10_001))).status).toBe(400);
  });

  it("combines approved community numbers and fresh public agency matches, keeping counts separate", async () => {
    const now = timestamp();
    const communityOnly = "+18435550180";
    const shared = "+18435550181";
    const agencyOnly = "+18435550182";
    const single = "+18435550183";
    const protectedNumber = "+18435550184";
    for (let reporter = 1; reporter <= 3; reporter++) {
      await report(reporter, communityOnly);
      await report(reporter, shared);
      await report(reporter, "+18435550185");
    }
    await env.DB.prepare("INSERT OR IGNORE INTO protected_numbers(number) VALUES (?)").bind(protectedNumber).run();
    try {
      expect((await importSnapshot("fcc", now, [
        candidate(shared, 1, now), candidate(agencyOnly, 2, now),
        candidate(single, 1, now), candidate(protectedNumber, 3, now),
      ])).status).toBe(200);
      expect((await importSnapshot("ftc", now, [candidate(shared, 2, now)])).status).toBe(200);
      const feedConfig = { ...config, PUBLIC_FEED_NUMBERS: [communityOnly, shared].join(",") };
      const response = await worker.fetch(new Request("https://junk.test/v1/public/screening.csv"), feedConfig);
      expect(response.headers.get("Content-Type")).toContain("text/csv");
      expect(await response.text()).toBe(
        "phone_number,community_report_count,community_distinct_installations,fcc_report_count,ftc_report_count\n" +
        `${communityOnly},3,3,0,0\n${shared},3,3,1,2\n${agencyOnly},0,0,2,0\n`,
      );
      const community = await worker.fetch(new Request("https://junk.test/v1/public/blocklist.csv"), feedConfig);
      expect(await community.text()).toBe(
        `phone_number,report_count,distinct_installations\n${communityOnly},3,3\n${shared},3,3\n`,
      );
    } finally {
      await env.DB.prepare("DELETE FROM protected_numbers WHERE number = ?").bind(protectedNumber).run();
    }
  });

  it("rejects stale imports, ignores outdated source revisions, and excludes protected numbers", async () => {
    const now = timestamp();
    const protectedNumber = "+18435550184";
    await env.DB.prepare("INSERT OR IGNORE INTO protected_numbers(number) VALUES (?)").bind(protectedNumber).run();
    try {
      expect((await importSnapshot("fcc", now - 3 * 86400, [])).status).toBe(400);
      expect((await importSnapshot("fcc", now, [candidate(protectedNumber, 3, now)])).status).toBe(200);
      expect((await importSnapshot("fcc", now - 1, [candidate("+18435550185", 3, now - 1)])).status).toBe(200);
      await env.DB.prepare("INSERT INTO screening_sources VALUES (?, ?, ?)").bind("ftc", now - 3 * 86400,
        JSON.stringify([candidate("+18435550186", 3, now - 3 * 86400)])).run();
      const response = await worker.fetch(new Request("https://junk.test/v1/screening/labels"), config);
      expect(await response.json()).toMatchObject({ numbers: [] });
      const feed = await callNoOrigin("GET", "/v1/public/screening.csv");
      expect((await feed.text()).trim().split("\n")).toHaveLength(1);
      expect(await (await callNoOrigin("GET", "/v1/public/screening-count")).json()).toEqual({ count: 0 });
    } finally {
      await env.DB.prepare("DELETE FROM protected_numbers WHERE number = ?").bind(protectedNumber).run();
    }
  });

  it("keeps snapshot expiry fresh even when a row's last_seen is near the 30-day cutoff", async () => {
    const now = timestamp();
    const cutoffRow = "+18435550190";
    const freshRow = "+18435550191";
    const communityRow = "+18435550192";
    // Oldest row is just inside the 30-day cutoff, so a per-row expiry would leave this list stale immediately.
    expect((await importSnapshot("fcc", now, [
      candidate(cutoffRow, 2, now - 30 * 86400 + 600), candidate(freshRow, 2, now - 100),
    ])).status).toBe(200);
    await env.DB.prepare(
      "INSERT INTO address_stats (address, reports, distinct_reporters, first_reported_at, last_reported_at, updated_at) VALUES (?, ?, ?, ?, ?, ?)",
    ).bind(communityRow, 3, 3, now - 30 * 86400 + 600, now - 30 * 86400 + 600, now).run();
    const response = await worker.fetch(new Request("https://junk.test/v1/screening/labels"), config);
    const body = await response.json() as { numbers: string[]; expires_at: number };
    expect(body.numbers).toEqual([cutoffRow, freshRow, communityRow].sort());
    // Allow slack for clock drift between the test's read and the server's.
    expect(body.expires_at - now).toBeGreaterThan(3600);
    expect(body.expires_at - now).toBeLessThanOrEqual(6 * 3600 + 5);
  });
});

describe("phone review queue", () => {
  const number = "+18435550180";
  const agencyNumber = "+18435550181";
  const token = "review-credential";
  const config = { DB: env.DB, PHONE_REVIEW_TOKEN: token, DASHBOARD_TOKEN: "stats-only" };
  const review = (decision?: string, caller = number, bearer = token, query = "") =>
    worker.fetch(new Request("https://junk.test/v1/admin/phone-reviews" + query, {
      method: decision ? "POST" : "GET", headers: bearer ? { Authorization: "Bearer " + bearer } : undefined,
      body: decision ? JSON.stringify({ number: caller, decision }) : undefined,
    }), config);

  it("authenticates review separately and requires a valid corroborated number for approval", async () => {
    expect((await review(undefined, number, "")).status).toBe(401);
    expect((await review("suppressed", number, "stats-only")).status).toBe(401);
    expect((await review("approved", "911")).status).toBe(400);
    expect((await review("approved")).status).toBe(409);
    await report(1, number);
    expect((await review("approved")).status).toBe(409);
    const match = await review(undefined, number, token, "?number=8435550180");
    expect(match.headers.get("cache-control")).toBe("no-store");
    expect(await match.json()).toMatchObject({ match: { number, reports: 1, decision: "pending" } });
  });

  it("publishes reviewed rows and keeps corrections out of community and agency outputs", async () => {
    for (let n = 1; n <= 3; n++) await report(n, number);
    const timestamp = Math.floor(Date.now() / 1000);
    await env.DB.prepare("INSERT INTO screening_sources VALUES (?, ?, ?)").bind("fcc", timestamp,
      JSON.stringify([{ number: agencyNumber, reports: 2, last_seen: timestamp }])).run();
    expect(await (await review()).json()).toMatchObject({ pending: [{ number, distinct_reporters: 3, decision: "pending" }] });
    expect(await (await call("GET", "/v1/public/blocklist.csv")).text()).not.toContain(number);
    expect((await review("approved")).status).toBe(200);
    expect((await review("approved")).status).toBe(200);
    expect((await blocklist()).numbers).toEqual([number]);
    expect(await (await review()).json()).toMatchObject({ pending: [], reviewed: [{ number, decision: "approved" }] });
    expect(await (await call("GET", "/v1/public/blocklist.csv")).text()).toContain(number);
    expect(await (await call("GET", "/v1/public/phone-search?q=8435550180")).json()).toMatchObject({ results: [{ address: number }] });
    expect((await review("reassigned")).status).toBe(200);
    expect((await review("suppressed", agencyNumber)).status).toBe(200);
    expect((await review("approved")).status).toBe(409);
    expect((await blocklist()).numbers).not.toContain(number);
    expect(await (await callNoOrigin("GET", "/v1/screening/labels")).json()).toMatchObject({ numbers: [] });
    expect((await (await callNoOrigin("GET", "/v1/public/screening.csv")).text()).trim().split("\n")).toHaveLength(1);
    expect(await (await call("GET", "/v1/public/phone-search?q=8435550180")).json()).toMatchObject({ results: [] });
    expect((await review("pending")).status).toBe(409);
    expect((await blocklist()).numbers).not.toContain(number);
    expect((await review("restore")).status).toBe(200);
    expect(await (await review()).json()).toMatchObject({ pending: [{ number, decision: "pending" }] });
    expect((await blocklist()).numbers).not.toContain(number);
    expect(await (await callNoOrigin("GET", "/v1/screening/labels")).json()).toMatchObject({ numbers: [number] });
    const audit = await env.DB.prepare("SELECT decision FROM phone_review_events WHERE number = ? ORDER BY id").bind(number).all();
    expect(audit.results).toEqual([{ decision: "approved" }, { decision: "reassigned" }, { decision: "pending" }]);
  });
});

describe("admin analytics and blocklist management", () => {
  const token = "admin-dashboard-token";
  const config = { DB: env.DB, DASHBOARD_TOKEN: token, DEVICE_COUNT_HMAC_KEY: "k".repeat(64) };
  const number = "+184" + "355" + "50200";
  const req = (path: string, method = "GET", body?: object) => worker.fetch(new Request("https://junk.test/v1/admin" + path, {
    method, headers: { Authorization: "Bearer " + token }, body: body ? JSON.stringify(body) : undefined,
  }), config);

  it("requires the dashboard token on both new endpoints", async () => {
    for (const path of ["/v1/admin/analytics", "/v1/admin/blocklist"]) {
      const unauth = await worker.fetch(new Request("https://junk.test" + path), { DB: env.DB, DASHBOARD_TOKEN: token });
      expect(unauth.status).toBe(401);
      const wrong = await worker.fetch(new Request("https://junk.test" + path, { headers: { Authorization: "Bearer nope" } }), config);
      expect(wrong.status).toBe(401);
    }
  });

  it("reports anonymous check-in and report analytics", async () => {
    await report(1, number);
    const today = Math.floor(Date.now() / 1000 / 86400);
    await env.DB.prepare("INSERT INTO device_presence (token_hash, last_seen_day) VALUES (?, ?)").bind("test-hash", today).run();
    const body = await (await req("/analytics")).json() as any;
    expect(body.checkins).toMatchObject({ enabled: true, total_known: 1, active_30d: 1, active_today: 1 });
    expect(body.checkins.last_checkin).toMatch(/^\d{4}-\d{2}-\d{2}$/);
    expect(body.reports_total).toBe(1);
    expect(body.reports_30d).toBe(1);
    expect(body.top_senders[0]).toMatchObject({ address: number, distinct_reporters: 1 });
    expect(body.app_versions_30d).toEqual([]);
  });

  it("lists corroborated candidates and manages decisions with the dashboard token", async () => {
    for (let n = 1; n <= 3; n++) await report(n, number);
    const listed = await (await req("/blocklist")).json() as any;
    expect(listed.pending).toMatchObject([{ address: number, distinct_reporters: 3, blocked: 0 }]);
    expect(listed.blocked).toEqual([]);

    expect((await req("/blocklist", "POST", { number: "911", action: "approve" })).status).toBe(400);
    expect((await req("/blocklist", "POST", { number, action: "delete" })).status).toBe(400);
    expect((await req("/blocklist", "POST", { number, action: "approve" })).status).toBe(200);
    const after = await (await req("/blocklist")).json() as any;
    expect(after.blocked).toMatchObject([{ address: number, blocked: 1 }]);
    expect(await (await call("GET", "/v1/blocklist")).json()).toMatchObject({ numbers: [number] });

    expect((await req("/blocklist", "POST", { number, action: "suppress" })).status).toBe(200);
    expect(await (await call("GET", "/v1/blocklist")).json()).toMatchObject({ numbers: [] });
    expect((await req("/blocklist", "POST", { number, action: "restore" })).status).toBe(200);
    const restored = await (await req("/blocklist")).json() as any;
    expect(restored.pending).toMatchObject([{ address: number, decision: "pending" }]);
    const audit = await env.DB.prepare("SELECT decision FROM phone_review_events WHERE number = ? ORDER BY id").bind(number).all();
    expect(audit.results.map((r: any) => r.decision)).toEqual(["approved", "suppressed", "pending"]);
  });

  it("refuses to approve numbers without community corroboration", async () => {
    await report(1, number);
    expect((await req("/blocklist", "POST", { number, action: "approve" })).status).toBe(409);
  });
});
