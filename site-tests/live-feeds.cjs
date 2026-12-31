const assert = require("node:assert/strict");

async function verify() {
  const Origin = "https://blockthejunk.com";
  async function read(path) {
    const response = await fetch("https://junk.sitekings.net/v1/" + path, {
      headers: { Origin }, redirect: "error", signal: AbortSignal.timeout(15000),
    });
    assert.equal(response.status, 200, path + " HTTP " + response.status);
    if (path.startsWith("public/")) {
      assert.ok(["*", Origin].includes(response.headers.get("Access-Control-Allow-Origin")), path + " CORS");
      assert.match(response.headers.get("Access-Control-Expose-Headers") || "", /(?:^|,)\s*x-count\s*(?:,|$)/i);
    }
    return response;
  }

  const full = await (await read("blocklist")).json();
  assert.ok(Array.isArray(full.numbers));
  assert.equal(full.count, full.numbers.length);
  for (const path of ["public/confirmed-count", "public/feed-status"]) {
    const response = await read(path);
    const { count } = await response.json();
    assert.ok(Number.isSafeInteger(count) && count >= 0, path);
    assert.equal(response.headers.get("X-Count"), String(count));
    if (path === "public/confirmed-count") assert.equal(count, full.numbers.length);
  }
  const text = await read("public/confirmed.txt");
  assert.equal(text.headers.get("X-Count"), String(full.numbers.length));
  assert.ok((await text.text()) === full.numbers.map(number => number + "\n").join(""),
    "Confirmed text does not match the full blocklist");
}

verify().catch(error => {
  console.error(error.message);
  process.exitCode = 1;
});
