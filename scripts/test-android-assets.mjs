import assert from "node:assert/strict";
import { readFile, stat } from "node:fs/promises";
import { resolve, join } from "node:path";
import { createHash } from "node:crypto";

const root = resolve(import.meta.dirname, "..");
const web = join(root, "android-web");
const html = await readFile(join(web, "index.html"), "utf8");
const config = JSON.parse(await readFile(join(root, "capacitor.config.json"), "utf8"));

assert.equal(config.appId, "com.kingdombali.driver");
assert.equal(config.server.hostname, "driver.kingdombali.com");
assert.equal(config.server.androidScheme, "https");
assert.equal(config.webDir, "android-web");
assert(html.includes('window.__BDG_ANDROID__ = true;'));
assert(!html.includes('navigator.serviceWorker.register('));
assert(html.includes('src="./vendor/supabase.min.js"'));
assert(html.includes('src="./vendor/xlsx.full.min.js"'));
assert(html.includes('src="operations.js?v=27"'));
assert(html.includes('new Worker("./excel-import-worker.js")'));
for (const file of ["operations.js", "sw.js", "manifest.webmanifest", "bdg-icon.svg", "excel-import-worker.js", "vendor/supabase.min.js", "vendor/xlsx.full.min.js"]) {
  assert((await stat(join(web, file))).size > 0, "Missing or empty " + file);
}
for (const [name, expected] of [
  ["supabase.min.js", "7i/4BYWz4Mn+lJfg2HWfEPfZQ7tmFKF3CTSKlXBpxWjNlLjcg+T6smpHG4gLmU1u"],
  ["xlsx.full.min.js", "EnyY0/GSHQGSxSgMwaIPzSESbqoOLSexfnSMN2AP+39Ckmn92stwABZynq1JyzdT"]
]) {
  const digest = createHash("sha384").update(await readFile(join(web, "vendor", name))).digest("base64");
  assert.equal(digest, expected, "Vendor integrity mismatch: " + name);
}
console.log("Android asset checks passed: bundled libraries, role UI, local Web Worker, no service worker bootstrap.");
