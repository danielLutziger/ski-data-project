-- Test recordings: flagged in the app's label sheet (isTest in metadata/run_NNN.json).
-- They stay in R2 and D1, but the dashboard figures leave them out.
ALTER TABLE labels ADD COLUMN is_test INTEGER NOT NULL DEFAULT 0;

-- The runs that count: everything not explicitly labeled as a test.
-- Unlabeled runs count as real.
CREATE VIEW real_runs AS
SELECT r.*
FROM runs r
WHERE NOT EXISTS (
  SELECT 1 FROM labels l
  WHERE l.run_id = r.id AND l.start_s IS NULL AND l.is_test = 1
);