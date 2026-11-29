import { readFile, mkdir, writeFile, copyFile, rm } from "node:fs/promises";
import { createHash } from "node:crypto";
import { resolve, join } from "node:path";

const root = resolve(import.meta.dirname, "..");
const output = join(root, "android-web");
const source = await readFile(join(root, "index.html"), "utf8");
const libraries = [
  {
    url: "https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.119.2/dist/umd/supabase.min.js",
    sri: "sha384-7i/4BYWz4Mn+lJfg2HWfEPfZQ7tmFKF3CTSKlXBpxWjNlLjcg+T6smpHG4gLmU1u",
    path: "vendor/supabase.min.js"
  },
  {
    url: "https://cdn.sheetjs.com/xlsx-0.20.3/package/dist/xlsx.full.min.js",
    sri: "sha384-EnyY0/GSHQGSxSgMwaIPzSESbqoOLSexfnSMN2AP+39Ckmn92stwABZynq1JyzdT",
    path: "vendor/xlsx.full.min.js"
  }
];

await rm(output, { recursive: true, force: true });
await mkdir(join(output, "vendor"), { recursive: true });
let html = source;
for (const library of libraries) {
  const original = `src="${library.url}"`;
  if (!html.includes(original) || !html.includes(library.sri)) {
    throw new Error(`Library URL or SRI changed in index.html: ${library.url}`);
  }
  const response = await fetch(library.url, { signal: AbortSignal.timeout(90000) });
  if (!response.ok) throw new Error(`Cannot download verified Android library: ${response.status} ${library.url}`);
  const data = Buffer.from(await response.arrayBuffer());
  const digest = "sha384-" + createHash("sha384").update(data).digest("base64");
  if (digest !== library.sri) {
    throw new Error(`SRI mismatch for ${library.url} — refusing Android build`);
  }
  await writeFile(join(output, library.path), data);
  html = html.replace(original, `src="./${library.path}"`);
}

const serviceWorkerScript = /<script>\s*if \("serviceWorker" in navigator\)[\s\S]*?<\/script>/;
if (!serviceWorkerScript.test(html)) {
  throw new Error("PWA service worker bootstrap changed; review Android disable rule");
}
html = html.replace(serviceWorkerScript, '<script>window.__BDG_ANDROID__ = true;</script>');
const css = `<style id="android-safe-area">
  html { min-height: 100%; }
  body { padding-top: env(safe-area-inset-top); padding-bottom: env(safe-area-inset-bottom); }
  input, select, textarea { font-size: 16px; }
</style>\n`;
if (!html.includes("</head>")) throw new Error("Missing HTML head");
html = html.replace("</head>", css + "</head>");
await writeFile(join(output, "index.html"), html);
for (const file of ["operations.js", "sw.js", "manifest.webmanifest", "bdg-icon.svg", "excel-import-worker.js"]) {
  await copyFile(join(root, file), join(output, file));
}
console.log("Prepared verified offline-bundled Android web assets in android-web/");
