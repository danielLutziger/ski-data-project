-- Multiple users.
-- R2 keys are now users/<user_id>/sessions/...; D1 ids carry the user: "1/2026-12-19_10-30".
-- Rows with the old ids are removed automatically by the catch-up job (prune) once
-- their files have been moved in R2.

-- a sensor belongs to the user whose upload first contained it
ALTER TABLE devices ADD COLUMN user_id INTEGER REFERENCES users(id);

CREATE INDEX sessions_user ON sessions(user_id);