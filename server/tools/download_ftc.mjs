import { join } from "node:path";
import { firefox } from "playwright";

const indexUrl = "https://www.ftc.gov/policy-notices/open-government/data-sets/do-not-call-data";
const filePath = /^\/sites\/default\/files\/(DNC_Complaint_Numbers_(\d{4}-\d{2}-\d{2})\.csv)$/;
const [directory, firstDay, lastDay] = process.argv.slice(2);
const browser = await firefox.launch();
try {
  const page = await browser.newPage({ acceptDownloads: true });
  const response = await page.goto(indexUrl, { waitUntil: "domcontentloaded", timeout: 45_000 });
  if (!response?.ok() || new URL(page.url()).origin !== new URL(indexUrl).origin) {
    throw new Error("FTC daily file index is unavailable");
  }
  const links = page.locator('a[href*="/DNC_Complaint_Numbers_"]');
  const files = new Map();
  for (const href of await links.evaluateAll(anchors => anchors.map(anchor => anchor.getAttribute("href")))) {
    const url = new URL(href, indexUrl);
    const match = filePath.exec(url.pathname);
    if (match && url.origin === new URL(indexUrl).origin && !url.search && !url.hash &&
        (href === url.pathname || href === url.href)) {
      files.set(match[2], { href, filename: match[1] });
    }
  }
  const days = [...files.keys()].filter(day => day <= lastDay).sort();
  const newest = days.at(-1);
  if (!newest || days[0] > firstDay || Date.parse(lastDay) - Date.parse(newest) > 4 * 86400_000) {
    throw new Error("FTC daily file index does not cover a fresh 30-day window");
  }
  const manifest = [];
  for (const day of days.filter(day => day >= firstDay)) {
    const { href, filename } = files.get(day);
    const [download] = await Promise.all([
      page.waitForEvent("download", { timeout: 45_000 }),
      links.and(page.locator(`a[href="${href}"]`)).first().click({ timeout: 45_000 }),
    ]);
    if (new URL(download.url()).href !== new URL(href, indexUrl).href) {
      throw new Error("Unexpected FTC daily file download URL");
    }
    await download.saveAs(join(directory, filename));
    manifest.push(filename);
  }
  console.log(JSON.stringify(manifest));
} finally {
  await browser.close();
}
