-- Keep pre-migration snapshots intact. A calendar change is one global event,
-- with a version above every route version published so far.
DROP VIEW current_timetables;
ALTER TABLE timetable_revisions RENAME TO route_revisions;

CREATE TABLE service_calendar (
    version INTEGER PRIMARY KEY CONSTRAINT calendar_mismatch_use_calendar_import CHECK (version > 0),
    updated_at TEXT NOT NULL,
    closures TEXT NOT NULL CHECK (json_valid(closures) AND json_type(closures) = 'array')
);

-- v1 deltas need the buses at the requested version, including calendar-only
-- versions. A new route snapshot in the same release wins over a calendar event.
CREATE VIEW timetable_events AS
SELECT r.* FROM route_revisions r
UNION ALL
SELECT r.route_id, c.version, r.route_name, r.origin_stop_id, r.destination_stop_id,
       c.updated_at, r.schedules, r.buses, r.source_revised_on
FROM service_calendar c JOIN route_revisions r
  ON r.version = (SELECT MAX(p.version) FROM route_revisions p
                  WHERE p.route_id = r.route_id AND p.version <= c.version)
WHERE r.version < c.version;

-- Keep the indexed route snapshots separate from the v1 calendar projection.
-- The Worker selects only buses for old versions, so the scalar projection
-- below is needed only when schedules are actually requested.
CREATE VIEW timetable_revisions AS
SELECT e.route_id, e.version, e.route_name, e.origin_stop_id, e.destination_stop_id, e.updated_at,
       CASE WHEN c.version IS NULL THEN e.schedules ELSE (
         WITH RECURSIVE
days(day, last_day) AS (
    SELECT json_extract(value, '$.from'), json_extract(value, '$.to')
    FROM json_each(c.closures)
    UNION ALL
    SELECT date(day, '+1 day'), last_day FROM days WHERE day < last_day
),
rules(kind, service_date, suspended, priority) AS (
    SELECT 'special', day, 1, 10 FROM days
    UNION ALL SELECT 'holiday', NULL, 1, 0
    UNION ALL SELECT 'weekday', NULL, 0, 0
    UNION ALL SELECT 'weekend', NULL, 1, 0
)
           SELECT json_group_array(json_object(
               'id', e.route_id || '-' || kind || coalesce('-' || service_date, ''),
               'is_suspended', json(CASE suspended WHEN 1 THEN 'true' ELSE 'false' END),
               'kind', kind, 'priority', priority, 'route_id', e.route_id,
               'service_date', service_date, 'valid_from', NULL, 'valid_until', NULL))
           FROM (SELECT * FROM rules ORDER BY priority DESC, kind, service_date LIMIT -1)
       ) END AS schedules,
       e.buses, e.source_revised_on
FROM timetable_events e
LEFT JOIN service_calendar c ON c.version = (
    SELECT max(version) FROM service_calendar WHERE version <= e.version
);

CREATE VIEW current_timetables AS
SELECT t.* FROM timetable_revisions t
JOIN (SELECT route_id, max(version) AS version FROM timetable_events GROUP BY route_id)
USING (route_id, version);
