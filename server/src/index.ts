import { isUuidV4, normalizeAddress, normalizeAny } from "./normalize";

export interface Env {
  DB: D1Database;
  BLOCK_THRESHOLD?: string;
  /** Curated, explicitly approved E.164 numbers for public redistribution. */
  PUBLIC_FEED_NUMBERS?: string;
  /** Server-to-server token for the owner dashboard. */
  DASHBOARD_TOKEN?: string;
  PHONE_REVIEW_TOKEN?: string;
  SCREENING_IMPORT_TOKEN?: string;
  SCREENING_ORIGIN?: string;
  SCREENING_ORIGIN_TOKEN?: string;
  /** Stable, random server-side key for the anonymous device counter only. */
  DEVICE_COUNT_HMAC_KEY?: string;
  /** Workers Rate Limiting binding keyed by client IP. In-memory at the edge; the IP is never stored. */
  REPORT_LIMITER?: { limit(opts: { key: string }): Promise<{ success: boolean }> };
}

const KINDS = ["call", "text", "email"];
const CATEGORIES = ["robocall", "scam", "phishing", "telemarketing", "political", "other"];
const EVENT_NAMES = new Set([
  "app_open", "setup_completed", "report_saved", "community_submit", "destination_opened",
  "destination_toggled", "blocklist_refreshed", "call_protection_status", "error", "agency_filing_recorded",
]);
const MAX_BODY_BYTES = 256 * 1024;
const RATE_LIMIT = 60;
const DEDUPE_SECONDS = 600;
const MAX_EVENTS = 50;
const DEVICE_ACTIVITY_DAYS = 30;
const SECONDS_PER_DAY = 86400;
const day = (timestamp: number) => Math.floor(timestamp / SECONDS_PER_DAY);
const presenceCutoff = (timestamp: number) => day(timestamp) - DEVICE_ACTIVITY_DAYS + 1;
const PRIVATE_HEADERS = { "Cache-Control": "no-store" };

class HttpError extends Error {
  constructor(public status: number, message: string, public headers: Record<string, string> = {}) {
    super(message);
  }
}

const json = (data: unknown, status = 200, headers: Record<string, string> = {}) =>
  new Response(JSON.stringify(data), { status, headers: { "Content-Type": "application/json", ...headers } });

/** Owner dashboard: static HTML page that fetches /v1/admin/analytics with a token entered in the page. */
const dashboardPage = () =>
  new Response(`<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Block the Junk — Dashboard</title>
<style>
:root{color-scheme:dark light}
body{font:15px/1.5 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;margin:0;background:#0d1117;color:#e6edf3}
main{max-width:760px;margin:0 auto;padding:24px 16px 48px}
h1{font-size:20px;margin:0 0 4px}
.sub{color:#8b949e;font-size:13px;margin-bottom:20px}
form{display:flex;gap:8px;margin-bottom:24px}
input{flex:1;padding:8px 10px;border:1px solid #30363d;border-radius:6px;background:#161b22;color:#e6edf3;font:inherit}
button{padding:8px 14px;border:0;border-radius:6px;background:#238636;color:#fff;font:inherit;cursor:pointer}
button:hover{background:#2ea043}
.cards{display:grid;grid-template-columns:repeat(auto-fill,minmax(160px,1fr));gap:12px}
.card{background:#161b22;border:1px solid #30363d;border-radius:8px;padding:14px}
.card .n{font-size:26px;font-weight:600}
.card .l{color:#8b949e;font-size:12px;margin-top:2px}
table{width:100%;border-collapse:collapse;margin-top:24px;font-size:13px}
th,td{text-align:left;padding:6px 8px;border-bottom:1px solid #21262d}
th{color:#8b949e;font-weight:500}
.err{color:#f85149;margin:12px 0}
#out{display:none}
h2{font-size:15px;margin:28px 0 8px;color:#8b949e;text-transform:uppercase;letter-spacing:.05em}
</style></head><body><main>
<h1>Block the Junk</h1>
<div class="sub">Owner dashboard — anonymous install counts and report volume. Token is kept only in this page.</div>
<form id="f"><input id="t" type="password" placeholder="Dashboard token" autocomplete="off"><button>Load</button></form>
<div class="err" id="err"></div>
<div id="out">
<div class="cards" id="cards"></div>
<h2>Daily check-ins (30 days)</h2>
<table id="daily"><thead><tr><th>Date</th><th>Active installs</th></tr></thead><tbody></tbody></table>
<h2>Top reported numbers</h2>
<table id="top"><thead><tr><th>Number</th><th>Reports</th><th>Distinct reporters</th></tr></thead><tbody></tbody></table>
<h2>App versions (30 days)</h2>
<table id="vers"><thead><tr><th>Version</th><th>Events</th><th>Installs</th></tr></thead><tbody></tbody></table>
</div>
</main>
<script>
const $=id=>document.getElementById(id);
const esc=s=>String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
function card(n,l){return '<div class="card"><div class="n">'+esc(n)+'</div><div class="l">'+esc(l)+'</div></div>'}
function rows(tb,items,fn){$(tb).querySelector('tbody').innerHTML=items.map(fn).join('')}
function render(d){
  const c=d.checkins||{};
  $('cards').innerHTML=[
    c.enabled?card(c.active_today,'Active today'):card('—','Install count off'),
    c.enabled?card(c.active_7d,'Active 7 days'):null,
    c.enabled?card(c.active_30d,'Active 30 days'):null,
    c.enabled?card(c.total_known,'Total known'):null,
    card(d.reports_total,'Total reports'),
    card(d.reports_30d,'Reports (30d)'),
    card(d.new_senders_7d,'New numbers (7d)'),
    c.enabled&&c.last_checkin?card(c.last_checkin,'Last check-in'):null,
  ].filter(Boolean).join('');
  rows('daily',(c.daily||[]).slice().reverse(),r=>'<tr><td>'+esc(r.date)+'</td><td>'+esc(r.count)+'</td></tr>');
  rows('top',d.top_senders||[],r=>'<tr><td>'+esc(r.address)+'</td><td>'+esc(r.reports)+'</td><td>'+esc(r.distinct_reporters)+'</td></tr>');
  rows('vers',d.app_versions_30d||[],r=>'<tr><td>'+esc(r.app_version)+'</td><td>'+esc(r.events)+'</td><td>'+esc(r.installs)+'</td></tr>');
  $('out').style.display='block';
}
$('f').addEventListener('submit',async e=>{
  e.preventDefault();$('err').textContent='';
  const token=$('t').value.trim();
  try{
    const r=await fetch('/v1/admin/analytics',{headers:{Authorization:'Bearer '+token}});
    if(!r.ok)throw new Error(r.status===401?'Invalid token.':('HTTP '+r.status));
    render(await r.json());
    try{sessionStorage.setItem('btj_dash_token',token)}catch(_){}
  }catch(err){$('err').textContent=err.message}
});
try{const s=sessionStorage.getItem('btj_dash_token');if(s){$('t').value=s;$('f').requestSubmit()}}catch(_){}
</script>
</body></html>`, { status: 200, headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" } });

const now = () => Math.floor(Date.now() / 1000);
const iso = (s: number) => new Date(s * 1000).toISOString();
const isObj = (v: unknown): v is Record<string, unknown> => typeof v === "object" && v !== null && !Array.isArray(v);

function threshold(env: Env): number {
  const n = parseInt(env.BLOCK_THRESHOLD ?? "3", 10);
  return Number.isFinite(n) && n >= 1 && n <= 1000 ? n : 3;
}

async function readJson(req: Request, maxBytes = MAX_BODY_BYTES): Promise<Record<string, unknown>> {
  const text = await req.text();
  if (text.length > maxBytes) throw new HttpError(413, "Request body is too large.");
  let v: unknown;
  try { v = JSON.parse(text); } catch { throw new HttpError(400, "Request body must be valid JSON."); }
  if (!isObj(v)) throw new HttpError(400, "Request body must be a JSON object.");
  return v;
}

function allow(req: Request, ...methods: string[]) {
  if (!methods.includes(req.method)) throw new HttpError(405, "Method not allowed.", { Allow: methods.join(", ") });
}

const PHONE_SQL = `length(address) = 12 AND substr(address, 1, 2) = '+1'
  AND substr(address, 3) NOT GLOB '*[^0-9]*'`;
const SUPPRESSED_SQL = "SELECT number FROM phone_reviews WHERE decision IN ('suppressed', 'reassigned')";
/** A public candidate must be a US number and pass all protection rules. */
const BLOCKABLE_SQL = `${PHONE_SQL}
  AND address NOT IN (SELECT number FROM protected_numbers)
  AND substr(address, 3) NOT IN (SELECT number FROM protected_numbers)
  AND address NOT IN (${SUPPRESSED_SQL})`;
const CONFIRMED_BLOCK_SQL = `${BLOCKABLE_SQL} AND review.decision = 'approved'`;

function recomputeStatements(db: D1Database, address: string, t: number): D1PreparedStatement[] {
  return [
    db.prepare("DELETE FROM address_stats WHERE address = ?").bind(address),
    db.prepare(
      `INSERT INTO address_stats (address, reports, distinct_reporters, first_reported_at, last_reported_at, updated_at)
       SELECT address, COUNT(*), COUNT(DISTINCT install_id), MIN(created_at), MAX(created_at), ?
       FROM reports WHERE address = ? GROUP BY address`,
    ).bind(t, address),
  ];
}

async function submitReport(req: Request, env: Env): Promise<Response> {
  const b = await readJson(req);
  if (!isUuidV4(b.install_id)) throw new HttpError(400, "install_id must be a UUID v4.");
  const installId = b.install_id.toLowerCase();
  if (typeof b.kind !== "string" || !KINDS.includes(b.kind)) throw new HttpError(400, "kind must be call, text or email.");
  const kind = b.kind;
  const address = normalizeAddress(kind, b.address);
  if (!address) throw new HttpError(400, "address is not a valid US phone number, short code or email.");
  let body: string | null = null;
  if (b.body !== undefined && b.body !== null) {
    if (typeof b.body !== "string") throw new HttpError(400, "body must be a string.");
    if (b.body.length > 4000) throw new HttpError(400, "body must be at most 4000 characters.");
    body = b.body;
  }
  let category: string | null = null;
  if (b.category !== undefined && b.category !== null) {
    if (typeof b.category !== "string" || !CATEGORIES.includes(b.category)) throw new HttpError(400, "category is not recognized.");
    category = b.category;
  }
  let occurredAt: string | null = null;
  if (b.occurred_at !== undefined && b.occurred_at !== null) {
    if (typeof b.occurred_at !== "string" || b.occurred_at.length > 40 || !/^\d{4}-\d\d-\d\d/.test(b.occurred_at) || isNaN(Date.parse(b.occurred_at)))
      throw new HttpError(400, "occurred_at must be an ISO-8601 date.");
    occurredAt = b.occurred_at;
  }
  let appVersion: string | null = null;
  if (b.app_version !== undefined && b.app_version !== null) {
    if (typeof b.app_version !== "string" || b.app_version.length > 32) throw new HttpError(400, "app_version must be a string of at most 32 characters.");
    appVersion = b.app_version;
  }

  if (env.REPORT_LIMITER) {
    const ip = req.headers.get("CF-Connecting-IP") ?? "unknown";
    const { success } = await env.REPORT_LIMITER.limit({ key: "r:" + ip });
    if (!success) throw new HttpError(429, "Too many reports from this network. Try again in a minute.", { "Retry-After": "60" });
  }

  const db = env.DB;
  const t = now();
  const respond = async (id: number) => {
    const s = await db.prepare("SELECT reports, distinct_reporters FROM address_stats WHERE address = ?").bind(address).first<{ reports: number; distinct_reporters: number }>();
    return json({ id, address, kind, reports: s?.reports ?? 1, distinct_reporters: s?.distinct_reporters ?? 1 });
  };

  if (b.client_report_id !== undefined && !isUuidV4(b.client_report_id))
    throw new HttpError(400, "client_report_id must be a UUID v4.");
  const key = typeof b.client_report_id === "string" ? b.client_report_id.toLowerCase() : null;
  const receipt = db.prepare(
    "SELECT r.id, r.address, r.kind FROM report_receipts k JOIN reports r ON r.id = k.report_id " +
    "WHERE k.install_id = ? AND k.client_report_id = ? AND r.install_id = k.install_id",
  ).bind(installId, key);
  type Receipt = { id: number; address: string; kind: string };
  const replay = (row: Receipt) => {
    if (row.address !== address || row.kind !== kind) throw new HttpError(409, "Report ID already used for another sender or kind.");
    return respond(row.id);
  };
  const recent = "SELECT id FROM reports WHERE install_id = ? AND address = ? AND kind = ? AND created_at > ? ORDER BY id DESC LIMIT 1";
  const match = [installId, address, kind, t - DEDUPE_SECONDS];
  if (key) {
    const prior = await receipt.first<Receipt>();
    if (prior) return replay(prior);
  } else {
    const prior = await db.prepare(recent).bind(...match).first<{id: number}>();
    if (prior) return respond(prior.id);
  }

  const bucket = Math.floor(t / 3600);
  const rl = await db.prepare(
    "INSERT INTO rate_limits (install_id, bucket, count) VALUES (?, ?, 1) ON CONFLICT (install_id, bucket) DO UPDATE SET count = count + 1 RETURNING count",
  ).bind(installId, bucket).first<{ count: number }>();
  if ((rl?.count ?? 1) > RATE_LIMIT) throw new HttpError(429, "Too many reports from this install. Try again later.", { "Retry-After": String(3600 - (t % 3600)) });
  if (Math.random() < 0.01) await db.prepare("DELETE FROM rate_limits WHERE bucket < ?").bind(bucket - 1).run();

  // Repeat both checks inside D1's transaction. A concurrent retry can win after the fast path.
  const results = await db.batch([
    db.prepare(
      "INSERT INTO reports (install_id, kind, address, body, category, occurred_at, app_version, created_at) " +
      "SELECT ?, ?, ?, ?, ?, ?, ?, ? WHERE NOT EXISTS (" + recent + ") AND NOT EXISTS " +
      "(SELECT 1 FROM report_receipts WHERE install_id = ? AND client_report_id = ?)",
    ).bind(installId, kind, address, body, category, occurredAt, appVersion, t, ...match, installId, key),
    ...recomputeStatements(db, address, t),
    ...(key ? [
      db.prepare("INSERT INTO report_receipts (install_id, client_report_id, report_id) " +
        "SELECT ?, ?, id FROM (" + recent + ") WHERE 1 ON CONFLICT (install_id, client_report_id) DO NOTHING")
        .bind(installId, key, ...match),
      receipt,
    ] : [db.prepare(recent).bind(...match)]),
  ]);
  const row = results[results.length - 1].results[0] as Receipt | undefined;
  if (!row) throw new HttpError(503, "Report receipt unavailable. Retry later.");
  return key ? replay(row) : respond(row.id);
}

async function blocklist(req: Request, env: Env): Promise<Response> {
  const url = new URL(req.url);
  const th = threshold(env);
  const sinceRaw = url.searchParams.get("since");
  let since = 0;
  if (sinceRaw !== null && sinceRaw !== "") {
    since = Number(sinceRaw);
    if (!Number.isFinite(since) || since < 0) throw new HttpError(400, "since must be unix seconds.");
  }
  const numbers = await confirmedNumbers(env, th, since);
  return json({ generated_at: now(), threshold: th, policy: "confirmed", count: numbers.length, numbers },
    200, { "Cache-Control": "public, max-age=900" });
}

const PUBLIC_HEADERS = { "Cache-Control": "public, max-age=900", "X-Content-Type-Options": "nosniff" };

function publicCountHeaders(count: number) {
  return {
    ...PUBLIC_HEADERS,
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Expose-Headers": "X-Count",
    "X-Count": String(count),
  };
}

async function confirmedNumbers(env: Env, th: number, since = 0): Promise<string[]> {
  const rows = await env.DB.prepare(
    `SELECT address FROM address_stats JOIN phone_reviews review ON review.number = address
     WHERE distinct_reporters >= ? AND MAX(updated_at, review.reviewed_at) >= ? AND ${CONFIRMED_BLOCK_SQL}
     ORDER BY address ASC`,
  ).bind(th, since).all<{ address: string }>();
  return rows.results.map(row => row.address);
}

async function confirmedExport(env: Env, plainText: boolean): Promise<Response> {
  const numbers = await confirmedNumbers(env, threshold(env));
  const headers = publicCountHeaders(numbers.length);
  if (!plainText) return json({ count: numbers.length }, 200, headers);
  return new Response(numbers.length ? numbers.join("\n") + "\n" : "", {
    headers: { ...headers, "Content-Type": "text/plain; charset=utf-8" },
  });
}

type PublishedNumber = { address: string; reports: number; distinct_reporters: number };

function legacyApprovals(env: Env): string[] {
  return [...new Set((env.PUBLIC_FEED_NUMBERS ?? "").split(/[\s,]+/)
    .filter(number => /^\+1[2-9]\d{2}[2-9]\d{6}$/.test(number)))].sort();
}

async function publishedNumbers(env: Env, prefix = "", limit = -1): Promise<PublishedNumber[]> {
  const result = await env.DB.prepare(`
    SELECT address, reports, distinct_reporters FROM address_stats
    WHERE distinct_reporters >= ? AND ${BLOCKABLE_SQL}
      AND address LIKE ?
      AND (address IN (SELECT number FROM phone_reviews WHERE decision = 'approved')
        OR (address IN (SELECT value FROM json_each(?)) AND address NOT IN (SELECT number FROM phone_reviews)))
    ORDER BY address LIMIT ?`
  ).bind(threshold(env), prefix + "%", JSON.stringify(legacyApprovals(env)), limit).all<PublishedNumber>();
  return result.results;
}

function phoneQuery(raw: unknown, exact: boolean): string {
  if (typeof raw !== "string" || raw.length > 32 || !/^\+?[0-9\s().-]+$/.test(raw.trim())) {
    throw new HttpError(400, "Enter a US phone number.", PRIVATE_HEADERS);
  }
  let digits = raw.replace(/\D/g, "");
  if (digits.startsWith("1")) digits = digits.slice(1);
  if ((raw.trim().startsWith("+") && !raw.trim().startsWith("+1")) ||
      digits.length > 10 || digits.length < (exact ? 10 : 3) || !/^[2-9]/.test(digits)) {
    throw new HttpError(400, exact ? "Enter the full 10-digit US number." : "Enter at least 3 digits of a US number.", PRIVATE_HEADERS);
  }
  return "+1" + digits;
}

async function directoryResults(env: Env, query: string) {
  const rows = await publishedNumbers(env, query, 26);
  return { results: rows.slice(0, 25), truncated: rows.length > 25 };
}

async function publicDirectory(req: Request, env: Env): Promise<Response> {
  const origin = req.headers.get("Origin") ?? "";
  const headers: Record<string, string> = { ...PUBLIC_HEADERS, Vary: "Origin" };
  if (["https://blockthejunk.com", "https://www.blockthejunk.com", "https://block-the-junk.site-kings.com"].includes(origin)) {
    headers["Access-Control-Allow-Origin"] = origin;
  }
  try {
    const query = phoneQuery(new URL(req.url).searchParams.get("q"), false);
    return json(await directoryResults(env, query), 200, headers);
  } catch (error) {
    if (error instanceof HttpError) return json({ error: error.message }, error.status, { ...headers, ...error.headers });
    throw error;
  }
}

async function mobileDirectory(req: Request, env: Env): Promise<Response> {
  const body = await readJson(req);
  if (!isUuidV4(body.install_id) || (body.mode !== "access" && body.mode !== "search" && body.mode !== "reverse")) {
    throw new HttpError(400, "A valid installation and lookup mode are required.", PRIVATE_HEADERS);
  }
  if (env.REPORT_LIMITER) {
    const { success } = await env.REPORT_LIMITER.limit({ key: "directory:" + (req.headers.get("CF-Connecting-IP") ?? "unknown") });
    if (!success) throw new HttpError(429, "Try again in a minute.", { ...PRIVATE_HEADERS, "Retry-After": "60" });
  }
  const qualified = await env.DB.prepare(
    "SELECT COUNT(*) AS count FROM (" +
    "SELECT DISTINCT r.address FROM reports r JOIN address_stats s USING (address) " +
    "WHERE r.install_id = ? AND r.kind IN ('call','text') AND s.distinct_reporters >= ? AND " + BLOCKABLE_SQL +
    " LIMIT 3)",
  ).bind(body.install_id.toLowerCase(), Math.max(3, threshold(env))).first<{ count: number }>();
  const validated = qualified?.count ?? 0;
  const access = { validated, required: 3 };
  if (body.mode === "access" || (body.mode === "search" && validated < access.required)) {
    return json({ ...access, results: [], truncated: false }, 200, PRIVATE_HEADERS);
  }
  const query = phoneQuery(body.q, body.mode === "reverse");
  const matches = await directoryResults(env, query);
  // Exact checks expose only already-published totals. Keep additional details earned.
  if (validated < access.required) return json({ validated, required: 0, ...matches }, 200, PRIVATE_HEADERS);
  if (body.mode !== "reverse" || !matches.results.length) return json({ ...access, ...matches }, 200, PRIVATE_HEADERS);

  const dates = await env.DB.prepare(
    "SELECT first_reported_at, last_reported_at FROM address_stats WHERE address = ?",
  ).bind(query).first<{ first_reported_at: number; last_reported_at: number }>();
  const sources = await env.DB.prepare(
    "SELECT kind, COUNT(*) AS count FROM reports WHERE address = ? GROUP BY kind ORDER BY kind",
  ).bind(query).all<{ kind: string; count: number }>();
  const profile = dates ? {
    first_reported_on: iso(dates.first_reported_at).slice(0, 10),
    last_reported_on: iso(dates.last_reported_at).slice(0, 10),
    sources: sources.results,
  } : null;
  return json({ ...access, ...matches, profile }, 200, PRIVATE_HEADERS);
}

async function publicFeed(env: Env, csv: boolean): Promise<Response> {
  const minimum = threshold(env);
  const rows = await publishedNumbers(env);

  if (!csv) return json({ count: rows.length, minimum_reporters: minimum }, 200, publicCountHeaders(rows.length));
  const body = ["phone_number,report_count,distinct_installations",
    ...rows.map(row => [row.address, row.reports, row.distinct_reporters].join(","))].join("\n") + "\n";
  return new Response(body, { headers: { ...PUBLIC_HEADERS, "Content-Type": "text/csv; charset=utf-8" } });
}

async function devicePresence(req: Request, env: Env): Promise<Response> {
  if (!env.DEVICE_COUNT_HMAC_KEY) {
    if (req.method === "DELETE") return json({}, 200, PRIVATE_HEADERS);
    throw new HttpError(503, "Device count is unavailable.", PRIVATE_HEADERS);
  }
  // A separate random token keeps counting independent of reports and usage events.
  const body = await readJson(req);
  if (Object.keys(body).length !== 1 || !isUuidV4(body.token)) {
    throw new HttpError(400, "Expected a random device token.", PRIVATE_HEADERS);
  }
  if (req.method === "POST" && env.REPORT_LIMITER) {
    const ip = req.headers.get("CF-Connecting-IP") ?? "unknown";
    const { success } = await env.REPORT_LIMITER.limit({ key: "presence:" + ip });
    if (!success) throw new HttpError(429, "Try again in a minute.", { ...PRIVATE_HEADERS, "Retry-After": "60" });
  }

  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey(
    "raw", encoder.encode(env.DEVICE_COUNT_HMAC_KEY), { name: "HMAC", hash: "SHA-256" }, false, ["sign"],
  );
  const signature = await crypto.subtle.sign("HMAC", key, encoder.encode("device-presence:v1:" + body.token.toLowerCase()));
  const hash = Array.from(new Uint8Array(signature), byte => byte.toString(16).padStart(2, "0")).join("");

  if (req.method === "DELETE") {
    await env.DB.prepare("DELETE FROM device_presence WHERE token_hash = ?").bind(hash).run();
  } else {
    await env.DB.prepare(
      `INSERT INTO device_presence (token_hash, last_seen_day) VALUES (?, ?)
       ON CONFLICT (token_hash) DO UPDATE SET last_seen_day = excluded.last_seen_day
       WHERE excluded.last_seen_day > device_presence.last_seen_day`,
    ).bind(hash, day(now())).run();
  }
  return json({}, 200, PRIVATE_HEADERS);
}

async function requireServiceToken(req: Request, token: string | undefined): Promise<void> {
  if (!token) throw new HttpError(503, "Service is unavailable.", PRIVATE_HEADERS);
  const encoder = new TextEncoder();
  const digest = (value: string) => crypto.subtle.digest("SHA-256", encoder.encode(value));
  const supplied = await digest(req.headers.get("Authorization") ?? "");
  const expected = await digest("Bearer " + token);
  const subtle = crypto.subtle as SubtleCrypto & { timingSafeEqual(a: ArrayBuffer, b: ArrayBuffer): boolean };
  if (!subtle.timingSafeEqual(supplied, expected)) throw new HttpError(401, "Unauthorized.", PRIVATE_HEADERS);

}

const SCREENING_IMPORT_MAX = 10_000;
/** 10,000 candidates are about 650 KB, above the limit for public requests. */
const SCREENING_MAX_BODY_BYTES = 1536 * 1024;
const SCREENING_MAX_AGE = 2 * 86400;
const COMPLAINT_MAX_AGE = 30 * 86400;
type ScreeningCandidate = { number: string; reports: number; last_seen: number };
type ExternalReportCounts = { fcc: number; ftc: number };

async function importScreening(req: Request, env: Env): Promise<Response> {
  await requireServiceToken(req, env.SCREENING_IMPORT_TOKEN);
  const body = await readJson(req, SCREENING_MAX_BODY_BYTES);
  if ((body.source !== "fcc" && body.source !== "ftc") ||
      !Array.isArray(body.candidates) || body.candidates.length > SCREENING_IMPORT_MAX ||
      typeof body.collected_at !== "number" || !Number.isSafeInteger(body.collected_at)) {
    throw new HttpError(400, "Invalid screening snapshot.", PRIVATE_HEADERS);
  }
  const timestamp = now();
  const collected = body.collected_at;
  if (collected > timestamp + 60 || collected <= timestamp - SCREENING_MAX_AGE) {
    throw new HttpError(400, "Screening snapshot timestamp is out of range.", PRIVATE_HEADERS);
  }
  const seen = new Set<string>();
  const rows: ScreeningCandidate[] = [];
  for (const candidate of body.candidates) {
    if (!isObj(candidate) || typeof candidate.number !== "string" ||
        !/^\+1[2-9]\d{2}[2-9]\d{6}$/.test(candidate.number) || seen.has(candidate.number) ||
        typeof candidate.reports !== "number" || !Number.isSafeInteger(candidate.reports) || candidate.reports < 1 ||
        typeof candidate.last_seen !== "number" || !Number.isSafeInteger(candidate.last_seen) ||
        candidate.last_seen > collected + 60 || candidate.last_seen <= collected - COMPLAINT_MAX_AGE) {
      throw new HttpError(400, "Invalid screening candidate.", PRIVATE_HEADERS);
    }
    seen.add(candidate.number);
    rows.push({ number: candidate.number, reports: candidate.reports, last_seen: candidate.last_seen });
  }
  await env.DB.prepare(
    "INSERT INTO screening_sources (source, collected_at, candidates_json) VALUES (?, ?, ?) " +
    "ON CONFLICT (source) DO UPDATE SET collected_at = excluded.collected_at, candidates_json = excluded.candidates_json " +
    "WHERE excluded.collected_at >= screening_sources.collected_at",
  ).bind(body.source, collected, JSON.stringify(rows)).run();
  return json({ accepted: rows.length }, 200, PRIVATE_HEADERS);
}

async function externalScreeningNumbers(env: Env) {
  const timestamp = now();
  const snapshots = await env.DB.prepare(
    "SELECT source, collected_at, candidates_json FROM screening_sources WHERE collected_at > ? AND source IN ('fcc', 'ftc')",
  ).bind(timestamp - SCREENING_MAX_AGE).all<{
    source: keyof ExternalReportCounts; collected_at: number; candidates_json: string;
  }>();
  const protectedRows = await env.DB.prepare(`SELECT number FROM protected_numbers UNION ${SUPPRESSED_SQL}`).all<{ number: string }>();
  const protectedNumbers = new Set(protectedRows.results.map(row => normalizeAny(row.number) ?? row.number));
  const counts = new Map<string, ExternalReportCounts>();
  // Labels stay fresh for the earlier of the 6 h cap and the 48 h snapshot
  // window (each source's own snapshot end), which may be less than 1 h away.
  // Rows are already filtered to their own 30-day window, so per-row expiry is
  // not a second cap.
  let snapshotExpiry: number | null = null;
  for (const snapshot of snapshots.results) {
    const sourceExpiry = snapshot.collected_at + SCREENING_MAX_AGE;
    snapshotExpiry = snapshotExpiry === null ? sourceExpiry : Math.min(snapshotExpiry, sourceExpiry);
    for (const row of JSON.parse(snapshot.candidates_json) as ScreeningCandidate[]) {
      if (row.last_seen <= timestamp - COMPLAINT_MAX_AGE || protectedNumbers.has(row.number)) continue;
      const reports = counts.get(row.number) ?? { fcc: 0, ftc: 0 };
      reports[snapshot.source] += row.reports;
      counts.set(row.number, reports);
    }
  }
  const expiresAt = Math.min(timestamp + 6 * 3600, snapshotExpiry ?? Infinity);
  for (const [number, reports] of counts) {
    if (reports.fcc + reports.ftc < 2) counts.delete(number);
  }
  return { counts, expiresAt };
}

async function hostedScreening(
  env: Env, mode: "labels" | "csv", community: [string, number, number?][],
): Promise<Response> {
  const origin = env.SCREENING_ORIGIN ? URL.parse(env.SCREENING_ORIGIN) : null;
  if (!origin || origin.protocol !== "https:" || origin.username || origin.password ||
      origin.search || origin.hash || !env.SCREENING_ORIGIN_TOKEN) {
    throw new HttpError(503, "Screening origin is unavailable.", PRIVATE_HEADERS);
  }
  const rows = await env.DB.prepare(`SELECT number FROM protected_numbers UNION ${SUPPRESSED_SQL}`).all<{ number: string }>();
  const excluded = rows.results.map(row => normalizeAny(row.number) ?? row.number);
  const type = mode === "labels" ? "application/json" : "text/csv; charset=utf-8";
  let remote: Response;
  try {
    const request = new Request(origin, {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-Screening-Key": env.SCREENING_ORIGIN_TOKEN },
      body: JSON.stringify({ mode, community, excluded }),
      redirect: "manual",
      signal: AbortSignal.timeout(8000),
    });
    remote = await fetch(request);
  } catch {
    throw new HttpError(503, "Screening origin is unavailable.", PRIVATE_HEADERS);
  }
  const maxAge = remote.headers.get("X-Screening-Max-Age");
  const mediaType = remote.headers.get("Content-Type")?.split(";", 1)[0].trim().toLowerCase();
  if (!remote.ok || !remote.body || mediaType !== type.split(";", 1)[0] ||
      maxAge === null || !/^\d{1,3}$/.test(maxAge) || Number(maxAge) > 300) {
    await remote.body?.cancel();
    throw new HttpError(503, "Screening origin is unavailable.", PRIVATE_HEADERS);
  }
  return new Response(remote.body, {
    headers: { ...PUBLIC_HEADERS, "Content-Type": type, "Cache-Control": `public, max-age=${maxAge}` },
  });
}

const CACHED_UNTIL = "X-Screening-Cached-Until";
const SCREENING_CSV_PATH = "/v1/public/screening.csv";
const SCREENING_CSV_HEADER = "phone_number,community_report_count,community_distinct_installations,fcc_report_count,ftc_report_count";

async function cachedScreening(
  req: Request, env: Env, path: string, load: () => Promise<Response>,
): Promise<Response> {
  if (!env.SCREENING_ORIGIN || !env.SCREENING_ORIGIN_TOKEN) return load();
  const key = new Request(new URL(path, req.url));
  const cache = (caches as CacheStorage & { default: Cache }).default;
  const prior = await cache.match(key);
  // Cloudflare may rewrite Cache-Control on a cache hit, so the expiry is kept in its own header.
  const remaining = Math.floor((Number(prior?.headers.get(CACHED_UNTIL)) - Date.now()) / 1000);
  if (prior && remaining > 0) {
    const hit = new Response(prior.body, prior);
    hit.headers.set("Cache-Control", `public, max-age=${Math.min(remaining, 30)}`);
    hit.headers.delete(CACHED_UNTIL);
    hit.headers.delete("Age");
    return hit;
  }
  await prior?.body?.cancel();
  const started = Date.now();
  const response = await load();
  const maxAge = Number(response.headers.get("Cache-Control")?.split("max-age=")[1]) || 0;
  if (response.ok && maxAge > 0) {
    // Cap both edge and downstream caching so reviews take effect promptly.
    const lifetime = Math.min(maxAge, 30);
    response.headers.set("Cache-Control", `public, max-age=${lifetime}`);
    const stored = response.clone();
    stored.headers.set(CACHED_UNTIL, String(started + lifetime * 1000));
    await cache.put(key, stored);
  }
  return response;
}

async function screeningLabels(env: Env): Promise<Response> {
  const timestamp = now();
  const community = await env.DB.prepare(`
      SELECT address, last_reported_at FROM address_stats
      WHERE distinct_reporters >= ? AND last_reported_at > ? AND ${BLOCKABLE_SQL}
      ORDER BY distinct_reporters DESC, last_reported_at DESC, address
      LIMIT ?`
    ).bind(Math.max(3, threshold(env)), timestamp - COMPLAINT_MAX_AGE, SCREENING_IMPORT_MAX)
    .all<{ address: string; last_reported_at: number }>();
  if (env.SCREENING_ORIGIN || env.SCREENING_ORIGIN_TOKEN) {
    return hostedScreening(env, "labels", community.results.map(row => [row.address, row.last_reported_at]));
  }
  const external = await externalScreeningNumbers(env);
  const numbers = new Set(external.counts.keys());
  let expiresAt = external.expiresAt;
  for (const row of community.results) {
    numbers.add(row.address);
  }
  return json({ numbers: [...numbers].sort(), expires_at: expiresAt }, 200,
    { ...PUBLIC_HEADERS, "Cache-Control": `public, max-age=${Math.max(0, Math.min(300, expiresAt - timestamp))}` });
}

async function combinedScreeningFeed(env: Env): Promise<Response> {
  const communityRows = await publishedNumbers(env);
  if (env.SCREENING_ORIGIN || env.SCREENING_ORIGIN_TOKEN) {
    return hostedScreening(env, "csv", communityRows.map(row => [row.address, row.reports, row.distinct_reporters]));
  }
  const external = await externalScreeningNumbers(env);
  const community = new Map(communityRows.map(row => [row.address, row]));
  const numbers = [...new Set([...community.keys(), ...external.counts.keys()])].sort();
  const rows = numbers.map(number => {
    const local = community.get(number);
    const agency = external.counts.get(number);
    return [number, local?.reports ?? 0, local?.distinct_reporters ?? 0, agency?.fcc ?? 0, agency?.ftc ?? 0].join(",");
  });
  const maxAge = Math.max(0, Math.min(300, external.expiresAt - now()));
  return new Response([SCREENING_CSV_HEADER, ...rows].join("\n") + "\n", {
    headers: { ...PUBLIC_HEADERS, "Content-Type": "text/csv; charset=utf-8", "Cache-Control": `public, max-age=${maxAge}` },
  });
}

function screeningCsv(req: Request, env: Env): Promise<Response> {
  return cachedScreening(req, env, SCREENING_CSV_PATH, () => combinedScreeningFeed(env));
}

async function screeningCount(req: Request, env: Env): Promise<Response> {
  const feed = await screeningCsv(req, env);
  const [header, ...rows] = (await feed.text()).trimEnd().split(/\r?\n/);
  if (header !== SCREENING_CSV_HEADER) {
    throw new HttpError(503, "Screening feed is unavailable.", PRIVATE_HEADERS);
  }
  return json({ count: rows.length }, 200, {
    ...PUBLIC_HEADERS,
    "Cache-Control": feed.headers.get("Cache-Control") ?? "no-store",
    "Access-Control-Allow-Origin": "*",
  });
}

const REVIEW_DECISIONS = ["approved", "suppressed", "reassigned", "pending"] as const;
type PhoneReviewDecision = typeof REVIEW_DECISIONS[number];
type PhoneReviewRow = {
  number: string; reports: number; distinct_reporters: number; last_reported_at: number | null;
  decision: PhoneReviewDecision; reviewed_at: number | null; protected: number;
};

async function phoneReviews(req: Request, env: Env): Promise<Response> {
  await requireServiceToken(req, env.PHONE_REVIEW_TOKEN);
  if (req.method === "POST") {
    const body = await readJson(req);
    const number = normalizeAddress("call", body.number);
    const restore = body.decision === "restore";
    const decision = restore ? "pending" : REVIEW_DECISIONS.find(value => value === body.decision);
    if (!number || !/^\+1[2-9]\d{2}[2-9]\d{6}$/.test(number) || !decision) {
      throw new HttpError(400, "A valid US number and review decision are required.", PRIVATE_HEADERS);
    }
    const row = await env.DB.prepare(`
      INSERT INTO phone_reviews (number, decision, reviewed_at)
      SELECT ?, ?, ?
      WHERE (? NOT IN ('approved', 'pending') OR ? = EXISTS (
        SELECT 1 FROM phone_reviews WHERE number = ? AND decision IN ('suppressed', 'reassigned')))
        AND (? <> 'approved' OR EXISTS (
        SELECT 1 FROM address_stats
        WHERE address = ? AND distinct_reporters >= ? AND ${PHONE_SQL}
          AND address NOT IN (SELECT number FROM protected_numbers)
          AND substr(address, 3) NOT IN (SELECT number FROM protected_numbers)))
      ON CONFLICT (number) DO UPDATE SET
        decision = excluded.decision,
        reviewed_at = CASE WHEN phone_reviews.decision <> excluded.decision
          THEN excluded.reviewed_at ELSE phone_reviews.reviewed_at END
      RETURNING number, decision, reviewed_at`
    ).bind(number, decision, now(), decision, Number(restore), number, decision, number, threshold(env)).first();
    if (!row) throw new HttpError(409, "The current review state or community corroboration does not allow that action.", PRIVATE_HEADERS);
    return json(row, 200, PRIVATE_HEADERS);
  }

  const input = new URL(req.url).searchParams.get("number");
  const minimum = threshold(env);
  const legacy = JSON.stringify(legacyApprovals(env));
  const fields = `COALESCE(s.reports, 0) AS reports,
    COALESCE(s.distinct_reporters, 0) AS distinct_reporters, s.last_reported_at,
    COALESCE(v.decision, CASE WHEN n.number IN (SELECT value FROM json_each(?))
      THEN 'approved' ELSE 'pending' END) AS decision, v.reviewed_at,
    EXISTS (SELECT 1 FROM protected_numbers WHERE number = n.number OR number = substr(n.number, 3)) AS protected`;
  const joins = "LEFT JOIN address_stats s ON s.address = n.number LEFT JOIN phone_reviews v ON v.number = n.number";
  if (input !== null) {
    const number = phoneQuery(input, true);
    if (!/^\+1[2-9]\d{2}[2-9]\d{6}$/.test(number)) {
      throw new HttpError(400, "A valid US number is required.", PRIVATE_HEADERS);
    }
    const match = await env.DB.prepare(`
      SELECT n.number, ${fields} FROM (SELECT ? AS number) n ${joins}`
    ).bind(legacy, number).first<PhoneReviewRow>();
    return json({ minimum_reporters: minimum, match }, 200, PRIVATE_HEADERS);
  }

  const pending = env.DB.prepare(`
    SELECT n.number, ${fields} FROM (
      SELECT address AS number FROM address_stats
      WHERE distinct_reporters >= ? AND ${BLOCKABLE_SQL}
        AND substr(address, 3, 1) BETWEEN '2' AND '9' AND substr(address, 6, 1) BETWEEN '2' AND '9'
        AND address NOT IN (SELECT number FROM phone_reviews WHERE decision = 'approved')
        AND (address IN (SELECT number FROM phone_reviews WHERE decision = 'pending')
          OR address NOT IN (SELECT value FROM json_each(?)))
      ORDER BY distinct_reporters DESC, last_reported_at DESC, address LIMIT 40
    ) n ${joins}
    ORDER BY s.distinct_reporters DESC, s.last_reported_at DESC, n.number`
  ).bind(legacy, minimum, legacy);
  const reviewed = env.DB.prepare(`
    SELECT n.number, ${fields} FROM (
      SELECT number FROM phone_reviews ORDER BY reviewed_at DESC, number LIMIT 20
    ) n ${joins}
    ORDER BY v.reviewed_at DESC, n.number`
  ).bind(legacy);
  const [pendingRows, reviewedRows] = await env.DB.batch<PhoneReviewRow>([pending, reviewed]);
  return json({ minimum_reporters: minimum, pending: pendingRows.results, reviewed: reviewedRows.results }, 200, PRIVATE_HEADERS);
}

async function dashboard(req: Request, env: Env): Promise<Response> {
  await requireServiceToken(req, env.DASHBOARD_TOKEN);
  const noStore = PRIVATE_HEADERS;
  const db = env.DB;
  const timestamp = now();
  const minimum = Math.max(3, threshold(env));
  const results = await db.batch([
    db.prepare("SELECT kind, COUNT(*) AS count FROM reports GROUP BY kind"),
    db.prepare("SELECT COUNT(*) AS count FROM device_presence WHERE last_seen_day >= ?").bind(presenceCutoff(timestamp)),
    db.prepare("SELECT COUNT(*) AS count FROM address_stats"),
    db.prepare(`SELECT
      COUNT(*) FILTER (WHERE distinct_reporters >= ? AND review.decision = 'approved') AS confirmed,
      COUNT(*) FILTER (WHERE distinct_reporters < ?) AS below_threshold,
      COUNT(*) FILTER (WHERE distinct_reporters >= ? AND
        substr(address, 3, 1) BETWEEN '2' AND '9' AND substr(address, 6, 1) BETWEEN '2' AND '9'
        AND (review.decision = 'pending' OR (review.decision IS NULL AND
          address NOT IN (SELECT value FROM json_each(?))))) AS awaiting_review
      FROM address_stats LEFT JOIN phone_reviews review ON review.number = address
      WHERE ${BLOCKABLE_SQL}`).bind(minimum, minimum, minimum, JSON.stringify(legacyApprovals(env))),
    db.prepare(`SELECT json_extract(props, '$.destination') AS destination,
                       json_extract(props, '$.receipt') AS receipt, COUNT(*) AS count
                FROM telemetry_events WHERE name = 'agency_filing_recorded' GROUP BY destination, receipt`),
  ]);
  const count = (index: number) => Number((results[index].results[0] as { count?: number } | undefined)?.count ?? 0);
  const numbers = results[3].results[0] as { confirmed: number; below_threshold: number; awaiting_review: number };
  return json({
    generated_at: timestamp,
    active_installations_30d: env.DEVICE_COUNT_HMAC_KEY ? count(1) : null,
    reported_senders: count(2),
    community_blocklist_size: numbers.confirmed,
    community_numbers: { minimum_installations: minimum, ...numbers },
    community_submissions: results[0].results,
    agency_filings: results[4].results,
  }, 200, noStore);
}

/** Usage analytics for the owner dashboard: anonymous check-ins, report volume, app versions. */
async function adminAnalytics(req: Request, env: Env): Promise<Response> {
  await requireServiceToken(req, env.DASHBOARD_TOKEN);
  const db = env.DB;
  const t = now();
  const today = day(t);
  const since30 = t - 30 * SECONDS_PER_DAY;
  const since7 = t - 7 * SECONDS_PER_DAY;
  const presence = env.DEVICE_COUNT_HMAC_KEY ? await db.batch([
    db.prepare("SELECT COUNT(*) AS count FROM device_presence WHERE last_seen_day >= ?").bind(today),
    db.prepare("SELECT COUNT(*) AS count FROM device_presence WHERE last_seen_day >= ?").bind(today - 6),
    db.prepare("SELECT COUNT(*) AS count FROM device_presence WHERE last_seen_day >= ?").bind(presenceCutoff(t)),
    db.prepare("SELECT COUNT(*) AS count FROM device_presence"),
    db.prepare("SELECT MAX(last_seen_day) AS last_day FROM device_presence"),
    db.prepare("SELECT last_seen_day, COUNT(*) AS count FROM device_presence WHERE last_seen_day >= ? GROUP BY last_seen_day ORDER BY last_seen_day").bind(presenceCutoff(t)),
  ]) : null;
  const stats = await db.batch([
    db.prepare("SELECT kind, COUNT(*) AS count FROM reports WHERE created_at >= ? GROUP BY kind").bind(since30),
    db.prepare("SELECT COUNT(*) AS count FROM reports"),
    db.prepare("SELECT COUNT(*) AS count FROM reports WHERE created_at >= ?").bind(since30),
    db.prepare("SELECT COUNT(*) AS count FROM address_stats WHERE first_reported_at >= ?").bind(since7),
    db.prepare("SELECT address, reports, distinct_reporters, last_reported_at FROM address_stats ORDER BY distinct_reporters DESC, reports DESC LIMIT 10"),
    db.prepare(`SELECT app_version, COUNT(*) AS events, COUNT(DISTINCT install_id) AS installs
      FROM telemetry_events WHERE name = 'app_open' AND created_at >= ? AND app_version IS NOT NULL
      GROUP BY app_version ORDER BY installs DESC LIMIT 10`).bind(since30),
  ]);
  const count = (rows: { count?: number }[] | undefined) => Number(rows?.[0]?.count ?? 0);
  const dayIso = (d: number) => new Date(d * SECONDS_PER_DAY * 1000).toISOString().slice(0, 10);
  return json({
    generated_at: t,
    checkins: presence ? {
      enabled: true,
      active_today: count(presence[0].results as { count?: number }[]),
      active_7d: count(presence[1].results as { count?: number }[]),
      active_30d: count(presence[2].results as { count?: number }[]),
      total_known: count(presence[3].results as { count?: number }[]),
      last_checkin: (presence[4].results[0] as { last_day?: number } | undefined)?.last_day != null
        ? dayIso(Number((presence[4].results[0] as { last_day: number }).last_day)) : null,
      daily: (presence[5].results as { last_seen_day: number; count: number }[]).map(r => ({ date: dayIso(r.last_seen_day), count: r.count })),
    } : { enabled: false },
    reports_30d_by_kind: stats[0].results,
    reports_total: count(stats[1].results as { count?: number }[]),
    reports_30d: count(stats[2].results as { count?: number }[]),
    new_senders_7d: count(stats[3].results as { count?: number }[]),
    top_senders: stats[4].results,
    app_versions_30d: stats[5].results,
  }, 200, PRIVATE_HEADERS);
}

type AdminBlocklistRow = {
  address: string; reports: number; distinct_reporters: number;
  first_reported_at: number | null; last_reported_at: number | null;
  decision: string | null; reviewed_at: number | null; blocked: boolean;
};

/** Owner-dashboard blocklist management: evidence-backed list plus approve/suppress/restore actions. */
async function adminBlocklist(req: Request, env: Env): Promise<Response> {
  await requireServiceToken(req, env.DASHBOARD_TOKEN);
  const minimum = threshold(env);
  if (req.method === "POST") {
    const body = await readJson(req);
    const number = normalizeAddress("call", body.number);
    const action = body.action;
    if (!number || !/^\+1[2-9]\d{2}[2-9]\d{6}$/.test(number)) {
      throw new HttpError(400, "A valid US number is required.", PRIVATE_HEADERS);
    }
    if (action !== "approve" && action !== "suppress" && action !== "restore") {
      throw new HttpError(400, "action must be approve, suppress or restore.", PRIVATE_HEADERS);
    }
    const decision = action === "approve" ? "approved" : action === "suppress" ? "suppressed" : "pending";
    const row = await env.DB.prepare(`
      INSERT INTO phone_reviews (number, decision, reviewed_at)
      SELECT ?, ?, ?
      WHERE (? NOT IN ('approved', 'pending') OR ? = EXISTS (
        SELECT 1 FROM phone_reviews WHERE number = ? AND decision IN ('suppressed', 'reassigned')))
        AND (? <> 'approve' OR EXISTS (
        SELECT 1 FROM address_stats
        WHERE address = ? AND distinct_reporters >= ? AND ${PHONE_SQL}
          AND address NOT IN (SELECT number FROM protected_numbers)
          AND substr(address, 3) NOT IN (SELECT number FROM protected_numbers)))
      ON CONFLICT (number) DO UPDATE SET
        decision = excluded.decision,
        reviewed_at = CASE WHEN phone_reviews.decision <> excluded.decision
          THEN excluded.reviewed_at ELSE phone_reviews.reviewed_at END
      RETURNING number, decision, reviewed_at`
    ).bind(number, decision, now(), decision, Number(action === "restore"), number,
      action, number, minimum).first();
    if (!row) throw new HttpError(409, "The current review state or community corroboration does not allow that action.", PRIVATE_HEADERS);
    return json(row, 200, PRIVATE_HEADERS);
  }

  const fields = `s.reports, s.distinct_reporters, s.first_reported_at, s.last_reported_at,
    v.decision AS decision, v.reviewed_at,
    COALESCE(v.decision = 'approved' AND s.distinct_reporters >= ? AND ${PHONE_SQL}
      AND s.address NOT IN (SELECT number FROM protected_numbers)
      AND substr(s.address, 3) NOT IN (SELECT number FROM protected_numbers)
      AND s.address NOT IN (SELECT number FROM phone_reviews WHERE decision IN ('suppressed', 'reassigned')), 0) AS blocked`;
  const pending = await env.DB.prepare(`
    SELECT s.address, ${fields} FROM address_stats s
    LEFT JOIN phone_reviews v ON v.number = s.address
    WHERE s.distinct_reporters >= ? AND ${BLOCKABLE_SQL}
      AND substr(s.address, 3, 1) BETWEEN '2' AND '9' AND substr(s.address, 6, 1) BETWEEN '2' AND '9'
      AND s.address NOT IN (SELECT number FROM phone_reviews WHERE decision = 'approved')
      AND s.address NOT IN (SELECT number FROM phone_reviews WHERE decision IN ('suppressed', 'reassigned'))
    ORDER BY s.distinct_reporters DESC, s.last_reported_at DESC, s.address LIMIT 50`
  ).bind(minimum, minimum).all<AdminBlocklistRow>();
  const blocked = await env.DB.prepare(`
    SELECT s.address, ${fields} FROM address_stats s
    JOIN phone_reviews v ON v.number = s.address AND v.decision = 'approved'
    WHERE ${PHONE_SQL}
    ORDER BY s.distinct_reporters DESC, s.last_reported_at DESC LIMIT 200`
  ).bind(minimum).all<AdminBlocklistRow>();
  return json({
    generated_at: now(), minimum_reporters: minimum,
    pending: pending.results, blocked: blocked.results,
  }, 200, PRIVATE_HEADERS);
}

async function lookup(req: Request, env: Env): Promise<Response> {
  const raw = new URL(req.url).searchParams.get("address");
  const address = normalizeAny(raw);
  if (!address) throw new HttpError(400, "address is not a valid US phone number, short code or email.");
  const s = await env.DB.prepare("SELECT * FROM address_stats WHERE address = ?").bind(address).first<{
    reports: number; distinct_reporters: number; first_reported_at: number; last_reported_at: number;
  }>();
  if (!s) return json({ address, reports: 0, distinct_reporters: 0, first_reported_at: null, last_reported_at: null, blocked: false });
  const ok = await env.DB.prepare(`SELECT 1 AS ok FROM address_stats JOIN phone_reviews review ON review.number = address
    WHERE address = ? AND distinct_reporters >= ? AND ${CONFIRMED_BLOCK_SQL}`)
    .bind(address, threshold(env)).first();
  return json({
    address, reports: s.reports, distinct_reporters: s.distinct_reporters,
    first_reported_at: iso(s.first_reported_at), last_reported_at: iso(s.last_reported_at), blocked: !!ok,
  });
}

function cleanProps(p: unknown): Record<string, string> | null {
  if (p === undefined || p === null) return {};
  if (!isObj(p)) return null;
  const entries = Object.entries(p);
  if (entries.length > 8) return null;
  const out: Record<string, string> = {};
  for (const [k, v] of entries) {
    if (typeof v !== "string" || v.length > 64 || k.length > 32) return null;
    out[k] = v;
  }
  return out;
}

async function telemetry(req: Request, env: Env): Promise<Response> {
  const b = await readJson(req);
  if (!isUuidV4(b.install_id)) throw new HttpError(400, "install_id must be a UUID v4.");
  const installId = b.install_id.toLowerCase();
  if (!Array.isArray(b.events)) throw new HttpError(400, "events must be an array.");
  if (b.events.length > MAX_EVENTS) throw new HttpError(400, "At most 50 events per request.");
  const str = (v: unknown, max: number) => (typeof v === "string" ? v.slice(0, max) : null);
  const appVersion = str(b.app_version, 32);
  const osVersion = str(b.os_version, 32);
  const t = now();
  const stmts: D1PreparedStatement[] = [];
  for (const e of b.events) {
    if (!isObj(e) || typeof e.name !== "string" || !EVENT_NAMES.has(e.name)) continue;
    const props = cleanProps(e.props);
    if (!props) continue;
    if (e.name === "agency_filing_recorded" &&
        (!["fcc", "ftc", "stateAG"].includes(props.destination) ||
         !["agency_confirmed", "user_confirmed"].includes(props.receipt))) continue;
    const at = typeof e.at === "string" && e.at.length <= 40 && !isNaN(Date.parse(e.at)) ? e.at : null;
    stmts.push(env.DB.prepare("INSERT INTO telemetry_events (install_id, name, at, props, app_version, os_version, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)")
      .bind(installId, e.name, at, JSON.stringify(props), appVersion, osVersion, t));
  }
  if (stmts.length) await env.DB.batch(stmts);
  return json({ accepted: stmts.length });
}

async function deleteInstall(installId: string, env: Env): Promise<Response> {
  if (!isUuidV4(installId)) throw new HttpError(400, "install_id must be a UUID v4.");
  const id = installId.toLowerCase();
  const db = env.DB;
  const addrs = await db.prepare("SELECT DISTINCT address FROM reports WHERE install_id = ?").bind(id).all<{ address: string }>();
  const [r, tel] = await db.batch([
    db.prepare("DELETE FROM reports WHERE install_id = ?").bind(id),
    db.prepare("DELETE FROM telemetry_events WHERE install_id = ?").bind(id),
    db.prepare("DELETE FROM rate_limits WHERE install_id = ?").bind(id),
  ]);
  const t = now();
  const stmts = addrs.results.flatMap((a) => recomputeStatements(db, a.address, t));
  for (let i = 0; i < stmts.length; i += 50) await db.batch(stmts.slice(i, i + 50));
  return json({ deleted: { reports: r.meta.changes, telemetry: tel.meta.changes } });
}

async function health(env: Env): Promise<Response> {
  try {
    await env.DB.prepare("SELECT 1").first();
    return json({ ok: true, db: true });
  } catch {
    return json({ ok: false, db: false }, 503);
  }
}

async function route(req: Request, env: Env): Promise<Response> {
  const path = new URL(req.url).pathname.replace(/\/+$/, "") || "/";
  if (path === "/.well-known/apple-app-site-association") {
    allow(req, "GET");
    return json({ classificationreport: { apps: ["37Y7346V62.net.sitekings.reportthejunk.native-report"] } });
  }
  if (path === "/v1/apple/classification-ack") {
    allow(req, "POST");
    // iOS needs an acknowledgement before offering to block the sender. Evidence stays
    // in the app's on-device vault. Do not read, log, forward, or persist the request body.
    return json({ ok: true });
  }
  if (path === "/health") { allow(req, "GET"); return health(env); }
  if (path === "/") { allow(req, "GET"); return dashboardPage(); }
  if (path === "/v1/reports") { allow(req, "POST"); return submitReport(req, env); }
  if (path === "/v1/screening/labels") { allow(req, "GET"); return cachedScreening(req, env, path, () => screeningLabels(env)); }
  if (path === "/v1/admin/screening/snapshot") { allow(req, "POST"); return importScreening(req, env); }
  if (path === "/v1/blocklist") { allow(req, "GET"); return blocklist(req, env); }
  if (path === "/v1/public/confirmed-count") { allow(req, "GET"); return confirmedExport(env, false); }
  if (path === "/v1/public/confirmed.txt") { allow(req, "GET"); return confirmedExport(env, true); }
  if (path === "/v1/public/blocklist.csv") { allow(req, "GET"); return publicFeed(env, true); }
  if (path === SCREENING_CSV_PATH) { allow(req, "GET"); return screeningCsv(req, env); }
  if (path === "/v1/public/screening-count") { allow(req, "GET"); return screeningCount(req, env); }
  if (path === "/v1/public/phone-search") { allow(req, "GET"); return publicDirectory(req, env); }
  if (path === "/v1/mobile/phone-directory") { allow(req, "POST"); return mobileDirectory(req, env); }
  if (path === "/v1/public/feed-status") { allow(req, "GET"); return publicFeed(env, false); }
  if (path === "/v1/admin/overview") { allow(req, "GET"); return dashboard(req, env); }
  if (path === "/v1/admin/analytics") { allow(req, "GET"); return adminAnalytics(req, env); }
  if (path === "/v1/admin/blocklist") { allow(req, "GET", "POST"); return adminBlocklist(req, env); }
  if (path === "/v1/admin/phone-reviews") { allow(req, "GET", "POST"); return phoneReviews(req, env); }
  if (path === "/v1/lookup") { allow(req, "GET"); return lookup(req, env); }
  if (path === "/v1/telemetry") { allow(req, "POST"); return telemetry(req, env); }
  if (path === "/v1/device-presence") { allow(req, "POST", "DELETE"); return devicePresence(req, env); }
  const m = path.match(/^\/v1\/installs\/([^/]+)$/);
  if (m) { allow(req, "DELETE"); return deleteInstall(decodeURIComponent(m[1]), env); }
  throw new HttpError(404, "Not found.");
}

const TELEMETRY_RETENTION_DAYS = 395;

/** Daily retention job: telemetry kept at most 395 days (~13 months); stale rate-limit buckets pruned. */
export async function runRetention(env: Env, t = now()) {
  const tel = await env.DB.prepare("DELETE FROM telemetry_events WHERE created_at < ?").bind(t - TELEMETRY_RETENTION_DAYS * 86400).run();
  const rl = await env.DB.prepare("DELETE FROM rate_limits WHERE bucket < ?").bind(Math.floor(t / 3600) - 1).run();
  const devices = await env.DB.prepare("DELETE FROM device_presence WHERE last_seen_day < ?").bind(presenceCutoff(t)).run();
  await env.DB.prepare("DELETE FROM screening_sources WHERE collected_at <= ?").bind(t - SCREENING_MAX_AGE).run();
  return { telemetry: tel.meta.changes, rate_limits: rl.meta.changes, device_presence: devices.meta.changes };
}

export default {
  async scheduled(_event: ScheduledController, env: Env, ctx: ExecutionContext): Promise<void> {
    ctx.waitUntil(runRetention(env));
  },
  async fetch(req: Request, env: Env): Promise<Response> {
    try {
      return await route(req, env);
    } catch (e) {
      if (e instanceof HttpError) return json({ error: e.message }, e.status, e.headers);
      console.error(e);
      return json({ error: "Internal error." }, 500);
    }
  },
} satisfies ExportedHandler<Env>;
