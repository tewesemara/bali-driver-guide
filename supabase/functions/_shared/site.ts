const sites = new Map([
  ["https://tewesemara.github.io", "https://tewesemara.github.io/bali-driver-guide/"],
  ["https://driver.kingdombali.com", "https://driver.kingdombali.com/"],
]);

export function requestSite(request: Request) {
  const origin = request.headers.get("Origin") ?? "";
  return {
    siteUrl: sites.get(origin) ?? sites.get("https://tewesemara.github.io")!,
    headers: {
      ...(sites.has(origin) ? { "Access-Control-Allow-Origin": origin } : {}),
      "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
      "Access-Control-Allow-Methods": "POST, OPTIONS",
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
      "Vary": "Origin",
    },
  };
}
