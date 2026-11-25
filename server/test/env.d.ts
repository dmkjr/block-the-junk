declare global {
  namespace Cloudflare {
    interface Env extends import("../src/index").Env {
      TEST_MIGRATIONS: unknown;
    }
  }
}
declare module "cloudflare:test" {
  interface ProvidedEnv extends import("../src/index").Env {
    TEST_MIGRATIONS: import("cloudflare:test").D1Migration[];
  }
}
export {};
