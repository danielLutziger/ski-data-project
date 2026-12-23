// Consolidated numbers of one user for the dashboard: GET /stats
//
// Everything about skiing counts real runs only (view real_runs, migration 0002).
// The data-quality numbers (samples, packets, lost) cover all recordings, tests included,
// because they describe the pipeline, not the skiing.

import type { Env } from "./index";

// every statement starts from the user's runs; ?1 = user id
const MINE = `
  WITH my_runs   AS (SELECT r.* FROM runs r      JOIN sessions s ON s.id = r.session_id WHERE s.user_id = ?1),
       my_real   AS (SELECT r.* FROM real_runs r JOIN sessions s ON s.id = r.session_id WHERE s.user_id = ?1),
       my_labels AS (SELECT l.* FROM labels l    JOIN my_runs r  ON r.id = l.run_id
                     WHERE l.start_s IS NULL AND l.is_test = 0),
       my_stats  AS (SELECT st.* FROM session_statistics st JOIN my_runs r ON r.id = st.run_id),
       run_dur   AS (SELECT run_id, MAX(duration_s) AS d FROM my_stats
                     WHERE run_id IN (SELECT id FROM my_real) GROUP BY run_id)`;

export async function stats(env: Env, userId: number): Promise<Response> {
  const db = env.DB;
  const q = (sql: string) => db.prepare(`${MINE} ${sql}`).bind(userId);

  const [totals, byRunType, bySnow, byTerrain, sessions] = await db.batch([
    q(`
      SELECT
        (SELECT COUNT(DISTINCT session_id) FROM my_real)                      AS sessions,
        (SELECT COUNT(*) FROM my_real)                                        AS runs,
        (SELECT COUNT(*) FROM my_runs) - (SELECT COUNT(*) FROM my_real)       AS test_runs,
        (SELECT COUNT(*) FROM my_labels)                                      AS labeled_runs,
        (SELECT COALESCE(SUM(d), 0) FROM run_dur)                             AS recorded_s,
        (SELECT COALESCE(SUM(distance_m), 0) FROM gps_summary
           WHERE run_id IN (SELECT id FROM my_real))                          AS distance_m,
        (SELECT COALESCE(SUM(descent_m), 0) FROM gps_summary
           WHERE run_id IN (SELECT id FROM my_real))                          AS descent_m,
        (SELECT COALESCE(SUM(ascent_m), 0) FROM gps_summary
           WHERE run_id IN (SELECT id FROM my_real))                          AS ascent_m,
        (SELECT COALESCE(SUM(rows), 0) FROM my_stats)                         AS samples,
        (SELECT COALESCE(SUM(packets), 0) FROM my_stats)                      AS packets,
        (SELECT COALESCE(SUM(lost_packets), 0) FROM my_stats)                 AS lost_packets,
        (SELECT COUNT(DISTINCT sd.device_id) FROM session_devices sd
           JOIN sessions s ON s.id = sd.session_id WHERE s.user_id = ?1)      AS devices,
        (SELECT COUNT(*) FROM recording_files f
           JOIN sessions s ON s.id = f.session_id
           WHERE s.user_id = ?1 AND f.error IS NOT NULL)                      AS file_errors`),
    q(`SELECT run_type, COUNT(*) AS runs, ROUND(AVG(feeling), 1) AS avg_feeling
       FROM my_labels GROUP BY run_type ORDER BY runs DESC`),
    q(`SELECT snow, COUNT(*) AS runs FROM my_labels GROUP BY snow ORDER BY runs DESC`),
    q(`SELECT terrain, COUNT(*) AS runs FROM my_labels GROUP BY terrain ORDER BY runs DESC`),
    q(`
      SELECT substr(s.id, instr(s.id, '/') + 1) AS id,          -- "2026-12-19_10-30", without the user prefix
             s.started_at,
             COUNT(r.id)                     AS runs,
             COALESCE(SUM(rd.d), 0)          AS recorded_s,
             COALESCE(SUM(g.distance_m), 0)  AS distance_m
      FROM sessions s
      JOIN my_real r          ON r.session_id = s.id
      LEFT JOIN run_dur rd    ON rd.run_id = r.id
      LEFT JOIN gps_summary g ON g.run_id = r.id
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