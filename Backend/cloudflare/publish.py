"""Generate a validated, repeatable D1 import from a timetable seed or public API."""
import argparse
import json
import math
import sqlite3
from contextlib import closing
from datetime import date
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Any
from urllib.parse import urlsplit
from urllib.request import Request, urlopen

from pydantic import BaseModel, ConfigDict, Field

from Backend.database import Database


DEFAULT_SEED = Path(__file__).resolve().parents[1] / 'seed.json'
SEED_KEYS = {'stops', 'routes', 'schedules', 'buses'}


class SeedModel(BaseModel):
    """Trips and schedules are validated by Database. Stops and routes reach SQL as they are."""
    model_config = ConfigDict(extra='forbid', strict=True, allow_inf_nan=False)

    id: str = Field(pattern=r'^[A-Za-z0-9_-]{1,80}$')
    name: str = Field(min_length=1, max_length=80, pattern=r'\S')


class SeedStop(SeedModel):
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)


class SeedRoute(SeedModel):
    origin_stop_id: str
    destination_stop_id: str
    # source_revision_dates() tells an omitted date from an explicit null.
    source_revised_on: Any = None


def validate_api_url(api):
    """urlopen() also accepts file: and ftp:. Plain HTTP is only for a local API."""
    url = urlsplit(api)
    local = url.hostname in ('localhost', '127.0.0.1', '::1')
    if not url.hostname or not (url.scheme == 'https' or (url.scheme == 'http' and local)):
        raise ValueError(f'The API URL must use https, or http on this computer: {api!r}')


def download_seed(api):
    validate_api_url(api)

    def read(path):
        request = Request(f'{api.rstrip("/")}/{path}', headers={
            'Accept': 'application/json',
            'User-Agent': 'BusTimeApp-TimetablePublisher/1.0',
        })
        with urlopen(request, timeout=15) as response:
            result = json.load(response)
        if result.get('schema_version', 1 if path == 'stops' else None) != 1:
            raise ValueError(f'Unsupported schema for {path}')
        return result

    stops = read('stops')['stops']
    catalog = read('routes')['routes']
    payload = {'stops': stops, 'routes': [], 'schedules': [], 'buses': []}
    versions = {}
    for route in catalog:
        route_id = route['id']
        if not route_id.isascii() or not route_id.replace('-', '').isalnum():
            raise ValueError(f'Invalid route ID: {route_id!r}')
        snapshot = read(f'timetables/{route_id}')
        if snapshot['route_id'] != route_id or snapshot['version'] != route['version']:
            raise ValueError('The timetable changed during export. Run the export again.')
        versions[route_id] = route['version']
        exported_route = {key: route[key] for key in ('id', 'name', 'origin_stop_id', 'destination_stop_id')}
        if 'source_revised_on' in snapshot:
            exported_route['source_revised_on'] = snapshot['source_revised_on']
        payload['routes'].append(exported_route)
        payload['schedules'].extend(snapshot['schedules'])
        for bus in snapshot['buses']:
            trip = {key: bus[key] for key in ('id', 'route_id', 'schedule_id', 'note')}
            trip['stops'] = [{key: stop[key] for key in ('stop_id', 'time')} for stop in bus['stops']]
            payload['buses'].append(trip)
    return payload, versions


def sql_value(value):
    if value is None:
        return 'NULL'
    # bool is a subclass of int. Callers convert it explicitly when a column stores 0 or 1.
    if isinstance(value, bool) or not isinstance(value, (int, float, str)):
        raise ValueError(f'Unsupported SQL value: {value!r}')
    if isinstance(value, float) and not math.isfinite(value):
        raise ValueError(f'Number must be finite: {value!r}')
    if isinstance(value, (int, float)):
        return str(value)
    if '\0' in value:
        raise ValueError('Text contains a null character')
    return "'" + value.replace("'", "''") + "'"


def json_value(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(',', ':'), allow_nan=False)


def values_sql(rows):
    return ',\n'.join('(' + ', '.join(map(sql_value, row)) + ')' for row in rows)


def source_revision_dates(routes):
    dates = {}
    for route in routes:
        if 'source_revised_on' not in route:
            continue
        value = route['source_revised_on']
        if value is not None:
            try:
                if date.fromisoformat(value).isoformat() != value:
                    raise ValueError()
            except (TypeError, ValueError) as error:
                raise ValueError(f"{route['id']}: source_revised_on must be YYYY-MM-DD or null") from error
        dates[route['id']] = value
    return dates


def calendar_sql(closures, *, initial_rules=None):
    """One row per calendar revision. Dates are inclusive service dates in Japan."""
    if not isinstance(closures, list):
        raise ValueError('Expected an array of closure periods')
    previous = None
    normalized = []
    days = 0
    for period in closures:
        if not isinstance(period, dict) or set(period) != {'from', 'to'}:
            raise ValueError('Each closure needs from and to')
        start, end = period['from'], period['to']
        for value in (start, end):
            if not isinstance(value, str) or date.fromisoformat(value).isoformat() != value:
                raise ValueError('Expected YYYY-MM-DD')
        if start > end or (previous and start <= previous):
            raise ValueError('Use ordered, non-overlapping periods')
        days += (date.fromisoformat(end) - date.fromisoformat(start)).days + 1
        if previous and (date.fromisoformat(start) - date.fromisoformat(previous)).days == 1:
            normalized[-1]['to'] = end
        else:
            normalized.append(dict(period))
        previous = end
    if days > 366:
        raise ValueError('Too many closure days for v1')
    data = sql_value(json_value(normalized))
    condition = f'(SELECT closures FROM service_calendar ORDER BY version DESC LIMIT 1) IS NOT {data}'
    if initial_rules:
        # A regular timetable import must never erase or silently ignore closures.
        # The named CHECK rejects mismatches before any trip or stop writes.
        return f"""WITH expected(route_id, schedules) AS (VALUES {values_sql(initial_rules)})
INSERT INTO service_calendar(version, updated_at, closures)
SELECT CASE WHEN EXISTS (SELECT 1 FROM service_calendar) THEN 0
            WHEN NOT EXISTS (SELECT 1 FROM route_revisions) THEN 1
            WHEN (SELECT count(DISTINCT version) FROM current_timetables) = 1
             AND NOT EXISTS (SELECT route_id, schedules FROM current_timetables EXCEPT SELECT * FROM expected)
             AND NOT EXISTS (SELECT * FROM expected EXCEPT SELECT route_id, schedules FROM current_timetables)
            THEN (SELECT max(version) FROM route_revisions)
            ELSE 0 END,
       strftime('%Y-%m-%dT%H:%M:%f000+00:00', 'now'), {data}
WHERE {condition};
"""
    return f"""INSERT INTO service_calendar(version, updated_at, closures)
SELECT max(coalesce((SELECT max(version) FROM route_revisions), 0),
           coalesce((SELECT max(version) FROM service_calendar), 0)) + 1,
       strftime('%Y-%m-%dT%H:%M:%f000+00:00', 'now'), {data}
WHERE {condition};
"""


def shared_closures(snapshot):
    """Reject route-specific rules rather than silently losing them on import."""
    route = snapshot['route_id']
    days = []
    normal = set()
    for rule in snapshot['schedules']:
        kind = rule['kind']
        day = rule['service_date']
        special = kind == 'special'
        suffix = f'special-{day}' if special else kind
        if (rule['id'] != f'{route}-{suffix}' or rule['is_suspended'] != (kind != 'weekday')
                or rule['valid_from'] or rule['valid_until'] or rule['priority'] != (10 if special else 0)):
            raise ValueError(f'{route}: incompatible shared calendar rule')
        if special:
            days.append(date.fromisoformat(day))
        else:
            normal.add(kind)
    if normal != {'weekday', 'weekend', 'holiday'} or any(
            bus['schedule_id'] != f'{route}-weekday' for bus in snapshot['buses']):
        raise ValueError(f'{route}: expected weekday trips and three standard rules')
    periods = []
    previous = None
    for day in sorted(days):
        if previous and (day - previous).days == 1:
            periods[-1]['to'] = day.isoformat()
        else:
            periods.append({'from': day.isoformat(), 'to': day.isoformat()})
        previous = day
    return periods


def validate_seed(seed, versions):
    if not isinstance(seed, dict) or set(seed) != SEED_KEYS:
        raise ValueError(f'The import needs exactly these keys: {sorted(SEED_KEYS)}')
    for key, label in (('stops', 'Stop'), ('routes', 'Route'), ('schedules', 'Schedule'), ('buses', 'Trip')):
        if len(seed[key]) != len({entry['id'] for entry in seed[key]}):
            raise ValueError(f'{label} IDs must be unique')
    for stop in seed['stops']:
        SeedStop.model_validate(stop)
    for route in seed['routes']:
        SeedRoute.model_validate(route)
    routes = {route['id'] for route in seed['routes']}
    if routes != {route['id'] for route in json.loads(DEFAULT_SEED.read_text())['routes']}:
        raise ValueError('The import must include all routes supported by the app')
    # A route without trips would replace the published timetable with an empty one.
    empty = routes - {bus['route_id'] for bus in seed['buses']}
    if empty:
        raise ValueError(f'Routes without trips: {sorted(empty)}')
    # SQLite ranks text above every number, so MAX() would keep a version such as '2' forever.
    for route, version in versions.items():
        if type(version) is not int or version < 1:
            raise ValueError(f'{route}: version must be a positive integer, not {version!r}')


def import_sql(seed, versions):
    validate_seed(seed, versions)
    source_dates = source_revision_dates(seed['routes'])

    with TemporaryDirectory() as tmp:
        seed_file = Path(tmp) / 'seed.json'
        seed_file.write_text(json_value(seed))
        db = Database(Path(tmp) / 'timetable.sqlite3', seed_path=seed_file)
        stops = values_sql(
            (s['id'], s['name'], s['latitude'], s['longitude']) for s in db.stops()
        )
        route_rows = []
        initial_rules = []
        closures = None
        for route in db.routes():
            snapshot = db.snapshot(route['id'])
            initial_rules.append((route['id'], json_value(snapshot['schedules'])))
            periods = shared_closures(snapshot)
            if closures is not None and periods != closures:
                raise ValueError('All routes must share the same calendar')
            closures = periods
            route_rows.append((
                route['id'], versions.get(route['id'], 1), route['name'], route['origin_stop_id'],
                route['destination_stop_id'], snapshot['updated_at'], '[]',
                json_value(snapshot['buses']), source_dates.get(route['id']), int(route['id'] in source_dates),
            ))

    return f"""{calendar_sql(closures, initial_rules=initial_rules)}
INSERT INTO stops (id, name, latitude, longitude) VALUES
{stops}
ON CONFLICT(id) DO UPDATE SET
    name = excluded.name, latitude = excluded.latitude, longitude = excluded.longitude;

WITH imported(route_id, version, route_name, origin_stop_id, destination_stop_id, updated_at, schedules, buses,
              source_revised_on, supplies_source_date) AS (
    VALUES {values_sql(route_rows)}
)
INSERT INTO route_revisions
    (route_id, version, route_name, origin_stop_id, destination_stop_id, updated_at, schedules, buses, source_revised_on)
SELECT imported.route_id, MAX(imported.version, COALESCE(current.version, 0) + 1),
       imported.route_name, imported.origin_stop_id, imported.destination_stop_id,
       imported.updated_at, imported.schedules, imported.buses,
       CASE WHEN imported.supplies_source_date THEN imported.source_revised_on ELSE current.source_revised_on END
FROM imported
LEFT JOIN current_timetables AS current ON current.route_id = imported.route_id
WHERE current.route_id IS NULL OR imported.route_name != current.route_name
   OR imported.origin_stop_id != current.origin_stop_id
   OR imported.destination_stop_id != current.destination_stop_id
   OR imported.buses != current.buses
   OR (imported.supplies_source_date AND imported.source_revised_on IS NOT current.source_revised_on);
"""


def published_state(db):
    calendar = db.execute('SELECT version, closures FROM service_calendar ORDER BY version DESC LIMIT 1').fetchone()
    routes = {
        route: (version, revised_on, {bus['id']: bus for bus in json.loads(buses)})
        for route, version, revised_on, buses in db.execute(
            'SELECT route_id, version, source_revised_on, buses FROM current_timetables ORDER BY route_id')
    }
    return calendar, dict(db.execute('SELECT id, json_array(name, latitude, longitude) FROM stops')), routes


def describe_changes(before, after):
    old_calendar, old_stops, old_routes = before
    new_calendar, new_stops, new_routes = after
    lines = []
    if old_calendar != new_calendar:
        lines.append(f'calendar: {old_calendar} -> {new_calendar}')
    lines.extend(f'stop {stop}: {old_stops.get(stop)} -> {value}'
                 for stop, value in sorted(new_stops.items()) if old_stops.get(stop) != value)
    for route, (version, revised_on, buses) in new_routes.items():
        old_version, old_revised_on, old_buses = old_routes.get(route, (None, None, {}))
        if version == old_version:
            lines.append(f'{route}: unchanged (version {version})')
            continue
        added = sorted(buses.keys() - old_buses.keys())
        removed = sorted(old_buses.keys() - buses.keys())
        changed = sorted(trip for trip in buses.keys() & old_buses.keys() if buses[trip] != old_buses[trip])
        lines.append(f'{route}: version {old_version} -> {version}, {len(old_buses)} -> {len(buses)} trips')
        lines.extend(f'  {label}: {", ".join(trips)}'
                     for label, trips in (('added', added), ('changed', changed), ('removed', removed)) if trips)
        if revised_on != old_revised_on:
            lines.append(f'  source_revised_on: {old_revised_on} -> {revised_on}')
    return lines


def dry_run(sql, backup):
    """Apply the import to an in-memory copy of a D1 export and describe what would change."""
    with closing(sqlite3.connect(':memory:')) as db:
        db.executescript(backup)
        before = published_state(db)
        db.execute('PRAGMA foreign_keys=ON')
        db.executescript(sql)
        return describe_changes(before, published_state(db))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument('--seed', type=Path, default=DEFAULT_SEED)
    source.add_argument('--from-api', metavar='BASE_URL')
    source.add_argument('--calendar', type=Path, help='Replace shared closures only (JSON array)')
    parser.add_argument('--output', required=True, type=Path)
    parser.add_argument('--dry-run', metavar='BACKUP_SQL', type=Path,
                        help='Rehearse on a copy of this D1 export before writing the output')
    args = parser.parse_args()
    if args.calendar:
        sql = calendar_sql(json.loads(args.calendar.read_text()))
    elif args.from_api:
        sql = import_sql(*download_seed(args.from_api))
    else:
        sql = import_sql(json.loads(args.seed.read_text()), {})
    if args.dry_run:
        print('\n'.join(dry_run(sql, args.dry_run.read_text())))
    args.output.write_text(sql)


if __name__ == '__main__':
    main()
