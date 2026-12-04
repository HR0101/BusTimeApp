CREATE TABLE stops (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    latitude REAL NOT NULL CHECK (latitude BETWEEN -90 AND 90),
    longitude REAL NOT NULL CHECK (longitude BETWEEN -180 AND 180)
);

CREATE TABLE timetable_revisions (
    route_id TEXT NOT NULL,
    version INTEGER NOT NULL CHECK (version > 0),
    route_name TEXT NOT NULL,
    origin_stop_id TEXT NOT NULL REFERENCES stops(id),
    destination_stop_id TEXT NOT NULL REFERENCES stops(id),
    updated_at TEXT NOT NULL,
    schedules TEXT NOT NULL CHECK (json_valid(schedules) AND json_type(schedules) = 'array'),
    buses TEXT NOT NULL CHECK (json_valid(buses) AND json_type(buses) = 'array'),
    PRIMARY KEY (route_id, version)
);

CREATE VIEW current_timetables AS
SELECT revision.*
FROM timetable_revisions AS revision
JOIN (
    SELECT route_id, MAX(version) AS version
    FROM timetable_revisions GROUP BY route_id
) AS current USING (route_id, version);
