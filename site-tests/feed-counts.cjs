const { resolve } = require("node:path");
const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { runInNewContext } = require("node:vm");
const test = require("node:test");

test("independent feed counts preserve zero and dated fallbacks", async () => {
  const html = readFileSync(resolve(__dirname, "../site/data/index.html"), "utf8");
  const elements = new Map([...html.matchAll(/data-([a-z]+)-(count|date)/g)]
    .map(([attr]) => ["[" + attr + "]", { hidden: false, textContent: "fallback" }]));
  const data = { "screening-count": 12345, "confirmed-count": 0, "feed-status": 2 };
  async function refresh() {
    runInNewContext(readFileSync(resolve(__dirname, "../site/assets/site.js"), "utf8"), {
      document: { querySelector: selector => elements.get(selector) },
      fetch: async url => {
        const count = data[url.split("/").pop()];
        if (count === undefined) throw Error("offline");
        return { ok: true, json: async () => ({ count }) };
      },
    });
    await new Promise(resolve => setImmediate(resolve));
  }
  await refresh();
  assert.equal(elements.get("[data-screening-count]").textContent, "12,345");
  assert.equal(elements.get("[data-confirmed-count]").textContent, "0");
  assert.equal(elements.get("[data-community-count]").textContent, "2");
  assert.equal(elements.get("[data-community-date]").hidden, true);
  for (const element of elements.values()) Object.assign(element, { hidden: false, textContent: "fallback" });
  delete data["screening-count"];
  data["confirmed-count"] = -1;
  await refresh();
  assert.equal(elements.get("[data-screening-date]").hidden, false);
  assert.equal(elements.get("[data-screening-count]").textContent, "fallback");
  assert.equal(elements.get("[data-confirmed-count]").textContent, "fallback");
  assert.equal(elements.get("[data-community-count]").textContent, "2");
});
