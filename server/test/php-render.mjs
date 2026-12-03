// Hosted-path agreement check: the Worker proxies to this origin in production
// (SCREENING_ORIGIN), so this PHP must compute the same expires_at rule
// (6 h cap, 1 h floor) as the TypeScript fallback in src/index.ts.
// Runs with plain Node; the vitest suite stays in the Cloudflare pool.
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const dirname = path.dirname(fileURLToPath(import.meta.url));
const phpPath = path.join(dirname, "..", "feed-origin", "index.php");
const tmp = mkdtempSync(path.join(tmpdir(), "screening-php-"));
const privateDir = path.join(tmp, "private");
mkdirSync(privateDir, { recursive: true });
const now = Math.floor(Date.now() / 1000);
const source = readFileSync(phpPath, "utf8");
const bootstrap =
  "$_SERVER['REQUEST_METHOD'] = 'POST';\n" +
  `$_SERVER['HTTP_X_SCREENING_KEY'] = ${JSON.stringify("r".repeat(32))};\n`;
const rewritten = source
  .replace(/declare\(strict_types=1\);/, "")
  .replace(
    "const PRIVATE_DIR = __DIR__ . '/../../private/block-the-junk-screening';",
    bootstrap + `const PRIVATE_DIR = ${JSON.stringify(privateDir)};`,
  );
if (!rewritten.includes(`const PRIVATE_DIR = ${JSON.stringify(privateDir)};`)) {
  throw new Error("PRIVATE_DIR const not found to rewrite");
}
const requestFile = path.join(tmp, "request.json");
const script = path.join(tmp, "index.php");
writeFileSync(script, rewritten.replaceAll("readJson('php://input', MAX_BODY)", "readJson($argv[1], MAX_BODY)"));
writeFileSync(requestFile, JSON.stringify({ mode: "labels", community: [], excluded: [] }));
writeFileSync(path.join(privateDir, "feed.json"), JSON.stringify({
  generated_at: now,
  rows: [
    ["+18435550191", 2, 0, now + 3600, 0],
    ["+18435550192", 0, 2, 0, now + 3600],
  ],
}));
writeFileSync(path.join(privateDir, "credentials.json"),
  JSON.stringify({ read_key: "r".repeat(32), publish_key: "p".repeat(32) }));
const out = execFileSync("php", [script, requestFile], { encoding: "utf8" });
const parsed = JSON.parse(out);
const expectedNumbers = ["+18435550191", "+18435550192"];
if (JSON.stringify(parsed.numbers) !== JSON.stringify(expectedNumbers)) {
  throw new Error(`numbers mismatch: ${JSON.stringify(parsed.numbers)}`);
}
if (!(parsed.expires_at - now > 3600 && parsed.expires_at - now <= 6 * 3600)) {
  throw new Error(`expires_at out of range: ${parsed.expires_at} (now ${now})`);
}
console.log("hosted screening origin: same 6 h cap / 1 h floor as the Worker fallback");
