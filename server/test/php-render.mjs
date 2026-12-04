// Hosted-path agreement check: the Worker proxies to this origin in production
// (SCREENING_ORIGIN), so this PHP must compute the same expires_at rule
// (6 h cap, earliest source's 48 h snapshot end, which may be less than 1 h
// away) as the TypeScript fallback in src/index.ts. Runs with plain Node; the
// vitest suite stays in the Cloudflare pool.
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const dirname = path.dirname(fileURLToPath(import.meta.url));
const phpPath = path.join(dirname, "..", "feed-origin", "index.php");
const now = Math.floor(Date.now() / 1000);

function render(feedRows, generatedAt, topLevel) {
  const tmp = mkdtempSync(path.join(tmpdir(), "screening-php-"));
  const privateDir = path.join(tmp, "private");
  mkdirSync(privateDir, { recursive: true });
  const source = readFileSync(phpPath, "utf8");
  const bootstrap =
    "$_SERVER['REQUEST_METHOD'] = 'POST';\n" +
    `$_SERVER['HTTP_X_SCREENING_KEY'] = ${JSON.stringify("r".repeat(32))};\n`;
  // Keep declare(strict_types=1) intact; the bootstrap goes in after it.
  const rewritten = source.replace(
    "const PRIVATE_DIR = __DIR__ . '/../../private/block-the-junk-screening';",
    bootstrap + `const PRIVATE_DIR = ${JSON.stringify(privateDir)};`,
  );
  if (!rewritten.includes("declare(strict_types=1);")) {
    throw new Error("declare(strict_types=1) was not preserved");
  }
  if (!rewritten.includes(`const PRIVATE_DIR = ${JSON.stringify(privateDir)};`)) {
    throw new Error("PRIVATE_DIR const not found to rewrite");
  }
  const input = rewritten.replaceAll("readJson('php://input', MAX_BODY)", "readJson($argv[1], MAX_BODY)");
  if (!input.includes("readJson($argv[1], MAX_BODY)")) {
    throw new Error("readJson('php://input', ...) substitution did not happen");
  }
  const script = path.join(tmp, "index.php");
  const requestFile = path.join(tmp, "request.json");
  writeFileSync(script, input);
  writeFileSync(requestFile, JSON.stringify({ mode: "labels", community: [], excluded: [] }));
  writeFileSync(path.join(privateDir, "feed.json"), JSON.stringify({
    generated_at: generatedAt,
    rows: feedRows,
    ...topLevel,
  }));
  writeFileSync(path.join(privateDir, "credentials.json"),
    JSON.stringify({ read_key: "r".repeat(32), publish_key: "p".repeat(32) }));
  const out = execFileSync("php", [script, requestFile], { encoding: "utf8" });
  return JSON.parse(out);
}

// Probe the interpreter once so a missing or too-old PHP skips the whole check,
// while any failure afterwards (a missing source file, a real render error) is
// a genuine failure of the check.
// Skipping is acceptable on a developer box; in CI or a release gate it must
// fail, so a missing PHP can never silently pass a pipeline.
const RELEASE_CONTEXT = ["CI", "GITHUB_ACTIONS", "CIRCLECI", "SK_RELEASE", "SITEKINGS_RELEASE"]
  .some((name) => process.env[name]);

function probePhp() {
  let why = null;
  try {
    const out = execFileSync("php", ["-r", "echo PHP_VERSION_ID;"], { encoding: "utf8" });
    const version = parseInt(out.trim(), 10);
    if (Number.isInteger(version) && version >= 80100) return;
    why = `php (PHP 8.1+ CLI) is too old on PATH (PHP_VERSION_ID=${out.trim()})`;
  } catch {
    why = "php (PHP 8.1+ CLI) not found on PATH";
  }
  if (RELEASE_CONTEXT) {
    throw new Error(`${why} - this is required in CI/release contexts`);
  }
  console.log(`SKIPPED: ${why}`);
  process.exit(0);
}

async function main() {
  probePhp();
  const cases = [
    {
      name: "fresh feed",
      rows: [
        ["+18435550191", 2, 0, now + 172800, 0],
        ["+18435550192", 0, 2, 0, now + 172800],
      ],
      generatedAt: now,
      topLevel: { fcc_until: now + 172800, ftc_until: now + 172800 },
      expectExp: 6 * 3600,
      numbers: ["+18435550191", "+18435550192"],
    },
    {
      // One source near its 48 h end: the origin must cap at that source, not at
      // the compile time + 48 h, so clients refetch before the stale source
      // ages out of the data.
      name: "fresh generated_at with one source near its 48h end",
      rows: [
        ["+18435550191", 2, 0, now + 3600, 0],
        ["+18435550192", 0, 2, 0, now + 172800],
      ],
      generatedAt: now,
      topLevel: { fcc_until: now + 3600, ftc_until: now + 172800 },
      expectExp: 3600,
      numbers: ["+18435550191", "+18435550192"],
    },
    {
      // A stale snapshot window may be less than 1 h away; expiry must not be
      // pushed past it.
      name: "stale feed whose snapshot window is under 1h away",
      rows: [
        ["+18435550191", 2, 0, now + 1800, 0],
        ["+18435550192", 0, 2, 0, now + 1800],
      ],
      generatedAt: now - 47.5 * 3600,
      topLevel: { fcc_until: now + 1800, ftc_until: now + 1800 },
      expectExp: 1800,
      numbers: ["+18435550191", "+18435550192"],
    },
    {
      // A source end that has already passed must be ignored, exactly as the
      // Worker fallback drops the stale source from its query; the fresh
      // source's end still caps the window.
      name: "stale source end is ignored",
      // The compiler never emits a row for a stale source: its own end is at or
      // before the compile time, so this row must not appear.
      rows: [
        ["+18435550191", 2, 0, now - 60, 0],
        ["+18435550192", 0, 2, 0, now + 172800],
      ],
      generatedAt: now,
      topLevel: { fcc_until: now - 60, ftc_until: now + 172800 },
      expectExp: 6 * 3600,
      expectFuture: true,
      numbers: ["+18435550192"],
    },
  ];
  for (const c of cases) {
    const parsed = render(c.rows, c.generatedAt, c.topLevel);
    if (JSON.stringify(parsed.numbers) !== JSON.stringify(c.numbers)) {
      throw new Error(`${c.name}: numbers mismatch: ${JSON.stringify(parsed.numbers)}`);
    }
    const diff = parsed.expires_at - now;
    if (!(diff >= c.expectExp - 30 && diff <= c.expectExp + 30)) {
      throw new Error(`${c.name}: expires_at out of range: ${parsed.expires_at} (now ${now}, expect ~${c.expectExp}s)`);
    }
    if (c.expectFuture && parsed.expires_at <= now) {
      throw new Error(`${c.name}: expires_at ${parsed.expires_at} is not in the future`);
    }
    console.log(`ok: ${c.name}`);
  }
}

main().catch((error) => {
  // A genuine failure of the check (missing source, render error) must surface,
  // not be misreported as a PHP skip.
  console.error(error);
  process.exit(1);
});
