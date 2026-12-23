// Extracts what the dashboard needs from one R2 object and writes it into D1.
//
// R2 layout:  users/<user_id>/sessions/<yyyy-MM-dd_HH-mm>/<raw|metadata|gps>/<file>
// The phone only ever sends the part from "sessions/" on; the Worker adds the user prefix.
//
// Raw .bin files are read on the RECORD level only (headers, seq, sync replies, first/last
// timestamp per packet), not row by row. That keeps the CPU time per file small.

import type { Env } from "./index";

const ROW = 42;          // <I19h
const HEADER = 24;       // "SKIR" + version + info(11) + startMs

/** what the phone may send: sessions/2026-12-19_10-30/raw/run_001_R.bin */
export const CLIENT_KEY =
  /^sessions\/\d{4}-\d{2}-\d{2}_\d{2}-\d{2}\/(raw|metadata|gps)\/[A-Za-z0-9._-]+$/;

/** what is stored in R2 */
export const KEY =
  /^users\/(\d+)\/sessions\/(\d{4}-\d{2}-\d{2})_(\d{2})-(\d{2})\/(raw|metadata|gps)\/([A-Za-z0-9._-]+)$/;

export const userPrefix = (userId: number) => `users/${userId}/`;

/** files uploaded before multi-user support live under sessions/ and belong to user 1 */
const LEGACY_PREFIX = "sessions/";
const LEGACY_USER = 1;

// ---------------------------------------------------------------- .bin parsing

export interface Recording {
  version: number;
  deviceId: string | null;
  firmware: number;
  format: number;
  hz: number;
  startMs: number;
  rows: number;
  packets: number;
  lost: number;
  syncs: number;
  syncDelayMs: number | null;
  durationS: number;
}

export function parseRecording(buf: ArrayBuffer): Recording {
  const u8 = new Uint8Array(buf);
  const v = new DataView(buf);
  if (u8.length < HEADER || String.fromCharCode(u8[0], u8[1], u8[2], u8[3]) !== "SKIR") {
    throw new Error("not a SKIR file");
  }

  // header: SKIR | version u8 | info <6s1sBBH | startMs u64
  const version = u8[4];
  const id = u8.subarray(5, 11);
  const deviceId = id.some((b) => b !== 0)
    ? Array.from(id, (b) => b.toString(16).padStart(2, "0")).join("")
    : null;
  const firmware = u8[12];
  const format = u8[13];
  const hz = v.getUint16(14, true);
  const startMs = Number(v.getBigUint64(16, true));

  let rows = 0, packets = 0, lost = 0, syncs = 0;
  let lastSeq: number | null = null;
  let firstT: number | null = null, lastT: number | null = null;
  let best: number | null = null;

  let o = HEADER;
  while (o < u8.length) {
    // record: [type u8 (v2+)] [len u16] [phone rx ms u64] [payload]
    let type = 1;
    if (version >= 2) { type = u8[o]; o += 1; }
    if (o + 10 > u8.length) break;
    const len = v.getUint16(o, true);
    const rxMs = Number(v.getBigUint64(o + 2, true));
    const body = o + 10;
    o = body + len;
    if (o > u8.length) break;                        // truncated last record

    if (type === 1 && len >= 4 + ROW) {              // data packet: <I seq + n rows
      const n = Math.floor((len - 4) / ROW);
      const seq = v.getUint32(body, true);
      if (lastSeq !== null && seq > lastSeq + 1) lost += seq - lastSeq - 1;
      lastSeq = seq;
      packets += 1;
      rows += n;
      if (firstT === null) firstT = v.getUint32(body + 4, true);
      lastT = v.getUint32(body + 4 + (n - 1) * ROW, true);
    } else if (type === 2 && len >= 16) {            // sync reply <QII, rx = t4
      const t1 = Number(v.getBigUint64(body, true));
      const t2 = v.getUint32(body + 8, true);
      const t3 = v.getUint32(body + 12, true);
      const delay = (rxMs - t1) - (t3 - t2);
      syncs += 1;
      if (best === null || delay < best) best = delay;
    }
  }

  return {
    version, deviceId, firmware, format, hz, startMs,
    rows, packets, lost, syncs, syncDelayMs: best,
    durationS: firstT !== null && lastT !== null ? (lastT - firstT) / 1000 : 0,
  };
}

// ---------------------------------------------------------------- catch-up (cron)

/**
 * Keeps D1 in step with R2. Each run:
 *  1. moves up to `max` legacy files from sessions/ to users/1/sessions/
 *  2. ingests up to `max` files that D1 doesn't know yet or whose size changed
 *  3. prunes D1 rows whose file is gone from R2 (e.g. the old keys after the move)
 * A file that was read but couldn't be parsed is stored with an `error` and not retried.
 */
export async function catchUp(env: Env, max: number) {
  const moved = await moveLegacy(env, max);

  const known = new Map<string, number>();
  const { results } = await env.DB
    .prepare(`SELECT key, size_bytes FROM recording_files`)
    .all<{ key: string; size_bytes: number }>();
  for (const r of results) known.set(r.key, r.size_bytes);

  const inR2 = new Set<string>();
  const todo: string[] = [];
  let cursor: string | undefined;
  do {
    const page = await env.BUCKET.list({ prefix: "users/", cursor });
    for (const o of page.objects) {
      if (!KEY.test(o.key)) continue;
      inR2.add(o.key);
      if (known.get(o.key) !== o.size) todo.push(o.key);
    }
    cursor = page.truncated ? page.cursor : undefined;
  } while (cursor);

  // metadata/ sorts before raw/, so a run's label is in place before its recordings
  todo.sort();
  const errors: string[] = [];
  let processed = 0;
  for (const key of todo.slice(0, max)) {
    try {
      await ingest(env, key);
      processed += 1;
    } catch (e) {
      errors.push(`${key}: ${e}`);
    }
  }

  const pruned = await prune(env, known, inR2);
  return { moved, missing: todo.length, processed, remaining: todo.length - processed, pruned, errors };
}

/** sessions/... → users/1/sessions/..., copy first, verify, then delete the old key */
async function moveLegacy(env: Env, max: number): Promise<number> {
  const page = await env.BUCKET.list({ prefix: LEGACY_PREFIX, limit: max });
  let moved = 0;
  for (const o of page.objects) {
    const obj = await env.BUCKET.get(o.key);
    if (!obj) continue;
    const target = userPrefix(LEGACY_USER) + o.key;
    const copy = await env.BUCKET.put(target, await obj.arrayBuffer(), { httpMetadata: obj.httpMetadata });
    if (copy && copy.size === o.size) {
      await env.BUCKET.delete(o.key);
      moved += 1;
    }
  }
  return moved;
}

/** removes D1 rows of files that no longer exist in R2, then runs/sessions left without files */
async function prune(env: Env, known: Map<string, number>, inR2: Set<string>): Promise<number> {
  // safety: an empty listing while D1 has data means something is off, not "delete everything"
  if (inR2.size === 0) return 0;
  const stale = [...known.keys()].filter((k) => !inR2.has(k)).slice(0, 100);
  if (stale.length === 0) return 0;

  const db = env.DB;
  await db.batch([
    // labels and statistics go with their file (ON DELETE CASCADE)
    ...stale.map((k) => db.prepare(`DELETE FROM recording_files WHERE key = ?1`).bind(k)),
    db.prepare(`DELETE FROM runs WHERE id NOT IN (SELECT run_id FROM recording_files WHERE run_id IS NOT NULL)`),
    db.prepare(`DELETE FROM sessions WHERE id NOT IN (SELECT session_id FROM recording_files)`),
  ]);
  return stale.length;
}

// ---------------------------------------------------------------- D1 writes

export async function ingest(env: Env, key: string): Promise<void> {
  const m = KEY.exec(key);
  if (!m) return;
  const [, user, date, hh, mm, kind, name] = m;
  const userId = Number(user);
  const sessionId = `${userId}/${date}_${hh}-${mm}`;

  const obj = await env.BUCKET.get(key);
  if (!obj) return;

  const db = env.DB;
  const stmts: D1PreparedStatement[] = [
    db.prepare(`INSERT INTO sessions (id, user_id, started_at) VALUES (?1, ?2, ?3) ON CONFLICT(id) DO NOTHING`)
      .bind(sessionId, userId, `${date} ${hh}:${mm}`),
  ];

  const runMatch = /^run_(\d+)/.exec(name);
  const runNumber = runMatch ? Number(runMatch[1]) : null;
  const runId = runMatch ? `${sessionId}/${runMatch[1]}` : null;

  const run = (startedAt: string | null) =>
    db.prepare(
      `INSERT INTO runs (id, session_id, run_number, started_at) VALUES (?1, ?2, ?3, ?4)
       ON CONFLICT(id) DO UPDATE SET started_at = COALESCE(excluded.started_at, runs.started_at)`,
    ).bind(runId, sessionId, runNumber, startedAt);

  // never INSERT OR REPLACE here: a replace deletes the row and cascades to its statistics
  const file = (side: string | null, deviceId: string | null, error: string | null) =>
    db.prepare(
      `INSERT INTO recording_files (key, session_id, run_id, device_id, kind, side, size_bytes, error)
       VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
       ON CONFLICT(key) DO UPDATE SET
         run_id = excluded.run_id, device_id = excluded.device_id, side = excluded.side,
         size_bytes = excluded.size_bytes, error = excluded.error, ingested_at = datetime('now')`,
    ).bind(key, sessionId, runId, deviceId, kind, side, obj.size, error);

  if (kind === "raw" && runId) {
    const side = /_([A-Za-z]+)\.bin$/.exec(name)?.[1] ?? null;
    let rec: Recording | null = null;
    let error: string | null = null;
    try {
      rec = parseRecording(await obj.arrayBuffer());
    } catch (e) {
      error = String(e);
    }

    stmts.push(run(rec ? new Date(rec.startMs).toISOString() : null));

    if (rec?.deviceId) {
      stmts.push(
        db.prepare(
          `INSERT INTO devices (id, side, firmware_version, format_version, sample_rate_hz, user_id)
           VALUES (?1, ?2, ?3, ?4, ?5, ?6)
           ON CONFLICT(id) DO UPDATE SET
             side = excluded.side, firmware_version = excluded.firmware_version,
             format_version = excluded.format_version, sample_rate_hz = excluded.sample_rate_hz,
             user_id = COALESCE(devices.user_id, excluded.user_id),
             last_seen_at = datetime('now')`,
        ).bind(rec.deviceId, side, rec.firmware, rec.format, rec.hz, userId),
        db.prepare(
          `INSERT INTO session_devices (session_id, device_id, side) VALUES (?1, ?2, ?3)
           ON CONFLICT DO NOTHING`,
        ).bind(sessionId, rec.deviceId, side),
      );
    }

    stmts.push(file(side, rec?.deviceId ?? null, error));

    if (rec) {
      stmts.push(
        db.prepare(
          `INSERT INTO session_statistics
             (file_key, run_id, side, file_version, rows, packets, lost_packets, syncs, sync_delay_ms, duration_s)
           VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)
           ON CONFLICT(file_key) DO UPDATE SET
             rows = excluded.rows, packets = excluded.packets, lost_packets = excluded.lost_packets,
             syncs = excluded.syncs, sync_delay_ms = excluded.sync_delay_ms,
             duration_s = excluded.duration_s, file_version = excluded.file_version`,
        ).bind(key, runId, side, rec.version, rec.rows, rec.packets, rec.lost,
               rec.syncs, rec.syncDelayMs, rec.durationS),
      );
    }
  } else if (kind === "metadata" && runId) {
    let label: Record<string, unknown> | null = null;
    let error: string | null = null;
    try {
      label = JSON.parse(await obj.text());
    } catch (e) {
      error = String(e);
    }
    const str = (x: unknown) => (x === undefined || x === null ? null : String(x));

    stmts.push(run(null), file(null, null, error));
    if (label) {
      stmts.push(
        db.prepare(
          `INSERT INTO labels (run_id, run_type, feeling, snow, terrain, confidence, notes, labeled_at, source_key, is_test)
           VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)
           ON CONFLICT(source_key) DO UPDATE SET
             run_type = excluded.run_type, feeling = excluded.feeling, snow = excluded.snow,
             terrain = excluded.terrain, confidence = excluded.confidence,
             notes = excluded.notes, labeled_at = excluded.labeled_at, is_test = excluded.is_test`,
        ).bind(runId, str(label.runType), typeof label.feeling === "number" ? label.feeling : null,
               str(label.snow), str(label.terrain), str(label.confidence), str(label.notes),
               str(label.labeledAt), key, label.isTest === true ? 1 : 0),   // missing in old labels → real
      );
    }
  } else {
    // gps (format still open) or a file without run number: just register it
    if (runId) stmts.push(run(null));
    stmts.push(file(null, null, null));
  }

  await db.batch(stmts);   // one transaction: all or nothing
}