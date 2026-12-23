// ski-sync Worker: the only door from the phone into R2, and the dashboard's data source.
//
//   GET  /ping                       → "ok" (checks URL + token)
//   GET  /list?prefix=sessions/      → { files: [{ key, size, uploaded }] }
//   PUT  /o/<key>                    → stores the body in R2, then ingests it into D1 in the background
//   POST /reindex?cursor=            → re-ingests R2 objects page by page, returns { processed, next }
//   POST /catchup                    → ingests up to 25 files that R2 has and D1 doesn't (also runs by cron)
//   GET  /stats                      → consolidated numbers for the dashboard
//
// There is deliberately no DELETE: a leaked token can add files, never remove them.

import { catchUp, ingest, KEY } from "./ingest";
import { stats } from "./stats";

export interface Env {
  BUCKET: R2Bucket;
  DB: D1Database;
  SYNC_TOKEN: string;
  STATS_PUBLIC?: string;   // "true" = /stats readable without token (aggregates only)
  STATS_ORIGIN?: string;   // CORS origin of the dashboard, e.g. "https://daniellutziger.dev"
}

export default {
  async fetch(req: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const url = new URL(req.url);

    // dashboard: optionally public, with CORS for the website
    if (url.pathname === "/stats" && env.STATS_PUBLIC === "true") {
      if (req.method === "OPTIONS") return cors(env, new Response(null, { status: 204 }));
      if (req.method === "GET") return cors(env, await stats(env));
    }

    if (!env.SYNC_TOKEN || req.headers.get("Authorization") !== `Bearer ${env.SYNC_TOKEN}`) {
      return new Response("unauthorized", { status: 401 });
    }

    if (req.method === "GET" && url.pathname === "/ping") {
      return new Response("ok");
    }

    if (req.method === "GET" && url.pathname === "/stats") {
      return stats(env);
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
      // answer the phone right away; the database update runs after the response
      ctx.waitUntil(ingest(env, key).catch((e) => console.error("ingest", key, e)));
      return Response.json({ key: obj.key, size: obj.size });
    }

    if (req.method === "POST" && url.pathname === "/reindex") {
      const page = await env.BUCKET.list({
        prefix: "sessions/",
        cursor: url.searchParams.get("cursor") || undefined,
        limit: 20,
      });
      const errors: string[] = [];
      for (const o of page.objects) {
        try {
          await ingest(env, o.key);
        } catch (e) {
          errors.push(`${o.key}: ${e}`);
        }
      }
      return Response.json({
        processed: page.objects.length,
        errors,
        next: page.truncated ? page.cursor : null,
      });
    }

    // same as the cron job, on demand: { missing, processed, remaining, errors }
    if (req.method === "POST" && url.pathname === "/catchup") {
      return Response.json(await catchUp(env, 25));
    }

    return new Response("not found", { status: 404 });
  },

  // cron trigger (wrangler.jsonc → triggers.crons): fills D1 with whatever R2 has and D1 doesn't
  async scheduled(_controller: ScheduledController, env: Env, ctx: ExecutionContext): Promise<void> {
    ctx.waitUntil(
      catchUp(env, 25).then((r) => console.log("catchUp", JSON.stringify(r))),
    );
  },
};

function cors(env: Env, res: Response): Response {
  const r = new Response(res.body, res);
  r.headers.set("Access-Control-Allow-Origin", env.STATS_ORIGIN ?? "*");
  r.headers.set("Access-Control-Allow-Methods", "GET, OPTIONS");
  return r;
}