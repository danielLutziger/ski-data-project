// Consolidated numbers for the dashboard: GET /stats

import type { Env } from "./index";

// run duration = the longest sensor of that run (L and R record the same run)
const RUN_DURATION = `SELECT run_id, MAX(duration_s) AS d FROM session_statistics GROUP BY run_id`;

export async function stats(env: Env): Promise<Response> {
  const db = env.DB;
  const [totals, byRunType, bySnow, byTerrain, sessions] = await db.batch([
    db.prepare(`
      SELECT
        (SELECT COUNT(*) FROM sessions)                                   AS sessions,
        (SELECT COUNT(*) FROM runs)                                       AS runs,
        (SELECT COUNT(*) FROM labels WHERE start_s IS NULL)               AS labeled_runs,
        (SELECT COALESCE(SUM(d), 0) FROM (${RUN_DURATION}))               AS recorded_s,
        (SELECT COALESCE(SUM(distance_m), 0) FROM gps_summary)            AS distance_m,
        (SELECT COALESCE(SUM(descent_m), 0) FROM gps_summary)             AS descent_m,
        (SELECT COALESCE(SUM(ascent_m), 0) FROM gps_summary)              AS ascent_m,
        (SELECT COALESCE(SUM(rows), 0) FROM session_statistics)           AS samples,
        (SELECT COALESCE(SUM(packets), 0) FROM session_statistics)        AS packets,
        (SELECT COALESCE(SUM(lost_packets), 0) FROM session_statistics)   AS lost_packets,
        (SELECT COUNT(*) FROM devices)                                    AS devices,
        (SELECT COUNT(*) FROM recording_files WHERE error IS NOT NULL)    AS file_errors`),
    db.prepare(`
      SELECT run_type, COUNT(*) AS runs, ROUND(AVG(feeling), 1) AS avg_feeling
      FROM labels WHERE start_s IS NULL GROUP BY run_type ORDER BY runs DESC`),
    db.prepare(`
      SELECT snow, COUNT(*) AS runs FROM labels WHERE start_s IS NULL GROUP BY snow ORDER BY runs DESC`),
    db.prepare(`
      SELECT terrain, COUNT(*) AS runs FROM labels WHERE start_s IS NULL GROUP BY terrain ORDER BY runs DESC`),
    db.prepare(`
      SELECT s.id, s.started_at,
             COUNT(r.id)              AS runs,
             COALESCE(SUM(rd.d), 0)   AS recorded_s,
             COALESCE(SUM(g.distance_m), 0) AS distance_m
      FROM sessions s
      LEFT JOIN runs r         ON r.session_id = s.id
      LEFT JOIN (${RUN_DURATION}) rd ON rd.run_id = r.id
      LEFT JOIN gps_summary g  ON g.run_id = r.id
      GROUP BY s.id
      ORDER BY s.started_at DESC
      LIMIT 100`),
  ]);

  return Response.json({
    totals: totals.results[0],
    byRunType: byRunType.results,
    bySnow: bySnow.results,
    byTerrain: byTerrain.results,
    sessions: sessions.results,
    generatedAt: new Date().toISOString(),
  });
}