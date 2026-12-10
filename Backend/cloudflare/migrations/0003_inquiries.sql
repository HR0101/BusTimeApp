CREATE TABLE inquiries (
    id TEXT PRIMARY KEY,
    category TEXT NOT NULL CHECK (category IN ('timetable_error', 'bug', 'feedback', 'other')),
    message TEXT NOT NULL CHECK (length(message) BETWEEN 1 AND 2000),
    route_id TEXT,
    route_name TEXT,
    trip_stops TEXT,
    service_date TEXT CHECK (service_date IS NULL OR (
        length(service_date) = 10
        AND substr(service_date, 1, 4) != '0000'
        AND date(service_date, '+0 days') IS service_date
    )),
    departure_time TEXT,
    arrival_time TEXT,
    app_version TEXT,
    locale TEXT,
    status TEXT NOT NULL DEFAULT 'new' CHECK (status IN ('new', 'reviewing', 'resolved', 'closed')),
    created_at TEXT NOT NULL
);

CREATE INDEX idx_inquiries_created_at ON inquiries (created_at);
CREATE INDEX idx_inquiries_status_created_at ON inquiries (status, created_at);
