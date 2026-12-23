// ski-sync Worker: the only door from the phones into R2, and the dashboard's data source.
//
//   GET  /ping                       → "ok" (checks URL + token)
//   GET  /list?prefix=sessions/      → { files: [{ key, size, uploaded }] }   (own files only)
//   PUT  /o/sessions/<...>           → stores the body under users/<id>/sessions/<...>, then ingests it
//   GET  /stats                      → consolidated numbers (docs/STATS_API.md); caller's own with a phone
//                                      token, STATS_USER's when public or with the read-only STATS_TOKEN
//   POST /reindex?cursor=            → admin: re-ingests R2 page by page
//   POST /catchup                    → admin: one run of the cron job
//
// Who is calling comes from the token, never from the request:
//   SYNC_TOKEN (Worker secret)  → admin, acts as user 1
//   personal tokens             → SHA-256 hash looked up in D1 authorizations (not revoked)
//
// There is deliberately no DELETE route: a leaked token can add files, never remove them.

import { catchUp, CLIENT_KEY, ingest, userPrefix } from "./ingest";
import { stats } from "./stats";

export interface Env {
  BUCKET: R2Bucket;
  DB: D1Database;
  SYNC_TOKEN: string;
  STATS_PUBLIC?: string;   // "true" = /stats of STATS_USER readable without token (aggregates only)
  STATS_ORIGIN?: string;   // CORS origin of the dashboard, e.g. "https://daniellutziger.dev"
  STATS_USER?: string;     // whose numbers the dashboard gets, default "1"
  STATS_TOKEN?: string;    // secret, read-only: allows GET /stats and nothing else (for a server-side fetch)
}

interface Caller {
  userId: number;
  admin: boolean;
}

export default {
  async fetch(req: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const url = new URL(req.url);

    // dashboard: public (browser fetch, CORS) or with the read-only STATS_TOKEN (server fetch)
    if (url.pathname === "/stats") {
      const dashboardUser = Number(env.STATS_USER ?? "1");
      const bearer = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/, "").trim();
      const readOnly = !!env.STATS_TOKEN && bearer === env.STATS_TOKEN.trim();
      if (env.STATS_PUBLIC === "true" || readOnly) {
        if (req.method === "OPTIONS") return cors(env, new Response(null, { status: 204 }));
        if (req.method === "GET") return cors(env, cacheFor(60, await stats(env, dashboardUser)));
      }
    }

    const caller = await authenticate(req, env, ctx);
    if (!caller) return new Response("unauthorized", { status: 401 });
    const own = userPrefix(caller.userId);              // "users/<id>/"

    if (req.method === "GET" && url.pathname === "/ping") {
      return new Response("ok");
    }

    if (req.method === "GET" && url.pathname === "/stats") {
      return stats(env, caller.userId);
    }

    if (req.method === "GET" && url.pathname === "/list") {
      const sub = url.searchParams.get("prefix") ?? "sessions/";
      if (!sub.startsWith("sessions/")) return new Response("bad prefix", { status: 400 });
      const files: { key: string; size: number; uploaded: string }[] = [];
      let cursor: string | undefined;
      do {
        const page = await env.BUCKET.list({ prefix: own + sub, cursor });
        for (const o of page.objects) {
          // the phone sees its keys without the user prefix
          files.push({ key: o.key.slice(own.length), size: o.size, uploaded: o.uploaded.toISOString() });
        }
        cursor = page.truncated ? page.cursor : undefined;
      } while (cursor);
      return Response.json({ files });
    }

    if (req.method === "PUT" && url.pathname.startsWith("/o/")) {
      const key = decodeURIComponent(url.pathname.slice(3));
      if (!CLIENT_KEY.test(key)) return new Response("bad key", { status: 400 });
      if (!req.body) return new Response("empty body", { status: 400 });

      const stored = own + key;
      const obj = await env.BUCKET.put(stored, req.body, {
        httpMetadata: { contentType: req.headers.get("Content-Type") ?? "application/octet-stream" },
      });
      // answer the phone right away; the database update runs after the response
      ctx.waitUntil(ingest(env, stored).catch((e) => console.error("ingest", stored, e)));
      return Response.json({ key, size: obj.size });
    }

    // ---- admin only

    if (!caller.admin) return new Response("not found", { status: 404 });

    if (req.method === "POST" && url.pathname === "/reindex") {
      const page = await env.BUCKET.list({
        prefix: "users/",
        cursor: url.searchParams.get("cursor") || undefined,
        limit: Number(url.searchParams.get("limit") ?? 10),
      });
      const errors: string[] = [];
      for (const o of page.objects) {
        try {
          await ingest(env, o.key);
        } catch (e) {
          errors.push(`${o.key}: ${e}`);
        }
      }
      return Response.json({ processed: page.objects.length, errors, next: page.truncated ? page.cursor : null });
    }

    if (req.method === "POST" && url.pathname === "/catchup") {
      return Response.json(await catchUp(env, 25));
    }

    return new Response("not found", { status: 404 });
  },

  // cron trigger (wrangler.jsonc → triggers.crons): keeps D1 in step with R2
  async scheduled(_controller: ScheduledController, env: Env, ctx: ExecutionContext): Promise<void> {
    ctx.waitUntil(
      catchUp(env, 25).then((r) => console.log("catchUp", JSON.stringify(r))),
    );
  },
};

async function authenticate(req: Request, env: Env, ctx: ExecutionContext): Promise<Caller | null> {
  const header = req.headers.get("Authorization") ?? "";
  if (!header.startsWith("Bearer ")) return null;
  const token = header.slice(7).trim();
  if (!token) return null;

  if (env.SYNC_TOKEN && token === env.SYNC_TOKEN) return { userId: 1, admin: true };

  const row = await env.DB
    .prepare(`SELECT id, user_id FROM authorizations WHERE token_hash = ?1 AND revoked_at IS NULL`)
    .bind(await sha256(token))
    .first<{ id: number; user_id: number }>();
  if (!row) return null;

  // at most one write per token and hour
  ctx.waitUntil(
    env.DB.prepare(
      `UPDATE authorizations SET last_used_at = datetime('now')
       WHERE id = ?1 AND (last_used_at IS NULL OR last_used_at < datetime('now', '-1 hour'))`,
    ).bind(row.id).run(),
  );
  return { userId: row.user_id, admin: false };
}

async function sha256(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

function cors(env: Env, res: Response): Response {
  const r = new Response(res.body, res);
  r.headers.set("Access-Control-Allow-Origin", env.STATS_ORIGIN ?? "*");
  r.headers.set("Access-Control-Allow-Methods", "GET, OPTIONS");
  r.headers.set("Access-Control-Allow-Headers", "Authorization");
  r.headers.set("Vary", "Origin");
  return r;
}

/** lets browsers and the dashboard's own cache reuse the answer for a while */
function cacheFor(seconds: number, res: Response): Response {
  const r = new Response(res.body, res);
  r.headers.set("Cache-Control", `public, max-age=${seconds}`);
  return r;
}