// ski-sync Worker: the only door from the phone into the R2 bucket.
//
//   GET  /ping                    → "ok" (checks URL + token)
//   GET  /list?prefix=sessions/   → { files: [{ key, size, uploaded }] }
//   PUT  /o/<key>                 → stores the request body under <key>, returns { key, size }
//

export interface Env {
  BUCKET: R2Bucket;
  SYNC_TOKEN: string;
}

// Only keys that mirror the app's folder layout are accepted:
// sessions/2026-12-19_10-30/raw/run_001_R.bin, .../metadata/run_001.json, .../gps/...
const KEY = /^sessions\/\d{4}-\d{2}-\d{2}_\d{2}-\d{2}\/(raw|metadata|gps)\/[A-Za-z0-9._-]+$/;

export default {
  async fetch(req: Request, env: Env): Promise<Response> {
    if (!env.SYNC_TOKEN || req.headers.get("Authorization") !== `Bearer ${env.SYNC_TOKEN}`) {
      return new Response("unauthorized", { status: 401 });
    }

    const url = new URL(req.url);

    if (req.method === "GET" && url.pathname === "/ping") {
      return new Response("ok");
    }

    if (req.method === "GET" && url.pathname === "/list") {
      const prefix = url.searchParams.get("prefix") ?? "sessions/";
      const files: { key: string; size: number; uploaded: string }[] = [];
      let cursor: string | undefined;
      do {
        const page = await env.BUCKET.list({ prefix, cursor });
        for (const o of page.objects) {
          files.push({ key: o.key, size: o.size, uploaded: o.uploaded.toISOString() });
        }
        cursor = page.truncated ? page.cursor : undefined;
      } while (cursor);
      return Response.json({ files });
    }

    if (req.method === "PUT" && url.pathname.startsWith("/o/")) {
      const key = decodeURIComponent(url.pathname.slice(3));
      if (!KEY.test(key)) return new Response("bad key", { status: 400 });
      if (!req.body) return new Response("empty body", { status: 400 });

      const obj = await env.BUCKET.put(key, req.body, {
        httpMetadata: { contentType: req.headers.get("Content-Type") ?? "application/octet-stream" },
      });
      return Response.json({ key: obj.key, size: obj.size });
    }

    return new Response("not found", { status: 404 });
  },
};