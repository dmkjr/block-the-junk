import path from "node:path";
import { defineConfig } from "vitest/config";
import { cloudflareTest, readD1Migrations } from "@cloudflare/vitest-pool-workers";

export default defineConfig(async () => {
  const migrations = await readD1Migrations(path.join(import.meta.dirname, "migrations"));
  return {
    plugins: [
      cloudflareTest({
        wrangler: { configPath: "./wrangler.toml" },
        miniflare: {
          bindings: { TEST_MIGRATIONS: migrations },
          ratelimits: { REPORT_LIMITER: { namespace_id: "7701", simple: { limit: 1000000, period: 60 } } },
        },
      }),
    ],
    test: { setupFiles: ["./test/setup.ts"] },
  };
});
