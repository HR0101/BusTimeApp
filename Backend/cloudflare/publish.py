"""Generate a validated, repeatable D1 import from a timetable seed or public API."""
import argparse
import json
from datetime import date
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.request import Request, urlopen

from Backend.database import Database


DEFAULT_SEED = Path(__file__).resolve().parents[1] / 'seed.json'


def download_seed(api):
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
    if isinstance(value, (int, float)):
        return str(value)
    if '\0' in value:
        raise ValueError('Text contains a null character')
    return "'" + value.replace("'", "''") + "'"


def json_value(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(',', ':'))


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


def import_sql(seed, versions):
    expected_routes = {route['id'] for route in json.loads(DEFAULT_SEED.read_text())['routes']}
    if {route['id'] for route in seed['routes']} != expected_routes:
        raise ValueError('The import must include all routes supported by the app')
    if len(seed['buses']) != len({bus['id'] for bus in seed['buses']}):
        raise ValueError('Trip IDs must be unique')
    if len(seed['schedules']) != len({schedule['id'] for schedule in seed['schedules']}):
        raise ValueError('Schedule IDs must be unique')
    source_dates = source_revision_dates(seed['routes'])

    with TemporaryDirectory() as tmp:
        seed_file = Path(tmp) / 'seed.json'
        seed_file.write_text(json_value(seed))
        db = Database(Path(tmp) / 'timetable.sqlite3', seed_path=seed_file)
        stops = values_sql(
            (s['id'], s['name'], s['latitude'], s['longitude']) for s in db.stops()
        )
        route_rows = []
        for route in db.routes():
            snapshot = db.snapshot(route['id'])
            route_rows.append((
                route['id'], versions.get(route['id'], 1), route['name'], route['origin_stop_id'],
                route['destination_stop_id'], snapshot['updated_at'], json_value(snapshot['schedules']),
                json_value(snapshot['buses']), source_dates.get(route['id']), int(route['id'] in source_dates),
            ))

    return f"""INSERT INTO stops (id, name, latitude, longitude) VALUES
{stops}
ON CONFLICT(id) DO UPDATE SET
    name = excluded.name, latitude = excluded.latitude, longitude = excluded.longitude;

WITH imported(route_id, version, route_name, origin_stop_id, destination_stop_id, updated_at, schedules, buses,
              source_revised_on, supplies_source_date) AS (
    VALUES {values_sql(route_rows)}
)
INSERT INTO timetable_revisions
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
   OR imported.schedules != current.schedules OR imported.buses != current.buses
   OR (imported.supplies_source_date AND imported.source_revised_on IS NOT current.source_revised_on);
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument('--seed', type=Path, default=DEFAULT_SEED)
    source.add_argument('--from-api', metavar='BASE_URL')
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    if args.from_api:
        seed, versions = download_seed(args.from_api)
    else:
        seed, versions = json.loads(args.seed.read_text()), {}
    args.output.write_text(import_sql(seed, versions))


if __name__ == '__main__':
    main()
