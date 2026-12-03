// Hosted-path agreement check: the Worker proxies to this origin in production
// (SCREENING_ORIGIN), so this PHP must compute the same expires_at rule
// (6 h cap, 1 h floor, 48 h snapshot window) as the TypeScript fallback in
// src/index.ts. Runs with plain Node; the vitest suite stays in the Cloudflare
// pool. Requires a PHP 8.1+ CLI on PATH.
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const dirname = path.dirname(fileURLToPath(import.meta.url));
const phpPath = path.join(dirname, "..", "feed-origin", "index.php");
const now = Math.floor(Date.now() / 1000);

function render(feedRows, generatedAt, community = []) {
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
  const input = rewritten.replace(/readJson\('php:\/\/input', MAX_BODY\)/g, "readJson($argv[1], MAX_BODY)");
  if (!input.includes("readJson($argv[1], MAX_BODY)")) {
    throw new Error("readJson('php://input', ...) substitution did not happen");
  }
  const script = path.join(tmp, "index.php");
  const requestFile = path.join(tmp, "request.json");
  writeFileSync(script, input);
  writeFileSync(requestFile, JSON.stringify({ mode: "labels", community, excluded: [] }));
  writeFileSync(path.join(privateDir, "feed.json"), JSON.stringify({ generated_at: generatedAt, rows: feedRows }));
  writeFileSync(path.join(privateDir, "credentials.json"),
    JSON.stringify({ read_key: "r".repeat(32), publish_key: "p".repeat(32) }));
  const out = execFileSync("php", [script, requestFile], { encoding: "utf8" });
  return JSON.parse(out);
}

function assertCase(name, parsed, expectSec) {
  if (!Array.isArray(parsed.numbers)) throw new Error(`${name}: numbers missing`);
  // Allow a few seconds of slack for clock drift between the two reads.
  const diff = parsed.expires_at - now;
  if (!(diff >= expectSec - 30 && diff <= expectSec + 30)) {
    throw new Error(`${name}: expires_at out of range: ${parsed.expires_at} (now ${now}, expect ~${expectSec}s)`);
  }
}

let out;
try {
  out = render([
    ["+18435550191", 2, 0, now + 3600, 0],
    ["+18435550192", 0, 2, 0, now + 3600],
  ], now);
  assertCase("fresh feed", out, 6 * 3600);
  out = render([
    ["+18435550191", 2, 0, now + 3600, 0],
    ["+18435550192", 0, 2, 0, now + 3600],
  ], now - 47.5 * 3600, [["+18435550193", now - 30 * 86400 + 600]]);
  assertCase("stale feed with community row near the 30-day cutoff", out, 30 * 60);
} catch (error) {
  if (error?.code === "ENOENT") {
    throw new Error("php (PHP 8.1+ CLI) not found on PATH; install it or skip this check (CI runs it)");
  }
  throw error;
}
// Fresh feed: both agency rows present. Stale feed: community row near the cutoff is present.
if (JSON.stringify(out.numbers) !== JSON.stringify(["+18435550191", "+18435550192", "+18435550193"])) {
  throw new Error(`unexpected numbers: ${JSON.stringify(out.numbers)}`);
}
console.log("hosted screening origin: same 6 h cap / 1 h floor as the Worker fallback");
