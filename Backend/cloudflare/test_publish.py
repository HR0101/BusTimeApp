import io
import json
import math
import random
import sqlite3
from contextlib import closing
from pathlib import Path

import pytest

from Backend.cloudflare import publish
from Backend.cloudflare.publish import DEFAULT_SEED, import_sql
from Backend.database import Database


MIGRATIONS = Path(__file__).with_name('migrations')


@pytest.fixture
def seed():
    return json.loads(DEFAULT_SEED.read_text())


@pytest.fixture
def published(seed):
    """A database that already serves the seed, like production before an update."""
    with closing(sqlite3.connect(':memory:')) as db:
        for migration in sorted(MIGRATIONS.glob('*.sql')):
            db.executescript(migration.read_text())
        db.executescript(import_sql(seed, {}))
        yield db


def test_source_revision_metadata_is_versioned_without_changing_buses():
    seed = json.loads(DEFAULT_SEED.read_text())
    route = seed['routes'][0]
    for entry in seed['routes']:
        entry.pop('source_revised_on')

    with closing(sqlite3.connect(':memory:')) as db:
        db.executescript((MIGRATIONS / '0001_timetable.sql').read_text())
        db.executescript((MIGRATIONS / '0002_source_revised_on.sql').read_text())
        db.executescript((MIGRATIONS / "0005_service_calendar.sql").read_text())
        db.executescript(import_sql(seed, {}))

        def revisions():
            return db.execute(
                'SELECT version, source_revised_on, buses FROM timetable_revisions '
                'WHERE route_id = ? ORDER BY version', (route['id'],),
            ).fetchall()

        buses = revisions()[0][2]
        route['source_revised_on'] = '2026-03-16'
        db.executescript(import_sql(seed, {}))
        assert revisions() == [(1, None, buses), (2, '2026-03-16', buses)]
        assert db.execute('SELECT COUNT(*) FROM timetable_revisions').fetchone()[0] == len(seed['routes']) + 1

        db.executescript(import_sql(seed, {}))
        route.pop('source_revised_on')
        db.executescript(import_sql(seed, {}))
        assert len(revisions()) == 2

        route['source_revised_on'] = None
        db.executescript(import_sql(seed, {}))
        assert revisions()[-1] == (3, None, buses)


@pytest.mark.parametrize('value', ['2026-02-30', '20260316', '2026-03-16T00:00:00Z', 20260316])
def test_invalid_source_revision_dates_are_rejected(value):
    seed = json.loads(DEFAULT_SEED.read_text())
    seed['routes'][0]['source_revised_on'] = value
    with pytest.raises(ValueError, match='source_revised_on must be YYYY-MM-DD or null'):
        import_sql(seed, {})


def test_shared_calendar_preserves_v1_versions_and_trip_history():
    from Backend.cloudflare.publish import calendar_sql

    seed = json.loads(DEFAULT_SEED.read_text())
    holiday = [{'from': '2026-12-30', 'to': '2027-01-03'}]
    with closing(sqlite3.connect(':memory:')) as db:
        for migration in sorted(MIGRATIONS.glob('*.sql')):
            db.executescript(migration.read_text())
        db.executescript(import_sql(seed, {}))
        db.executescript(calendar_sql(holiday))
        db.executescript(calendar_sql(holiday))
        with pytest.raises(sqlite3.IntegrityError, match='calendar_mismatch'):
            db.executescript(import_sql(seed, {}))
        for entry in seed['routes']:
            for day in ('2026-12-30', '2026-12-31', '2027-01-01', '2027-01-02', '2027-01-03'):
                seed['schedules'].append(dict(id=entry['id']+'-special-'+day, route_id=entry['id'],
                                              kind='special', service_date=day, is_suspended=True, priority=10))
        db.executescript(import_sql(seed, {}))
        rows = db.execute('SELECT route_id, version, schedules, buses FROM current_timetables').fetchall()
        assert len(rows) == 5
        assert db.execute('SELECT count(*) FROM route_revisions').fetchone()[0] == 5
        for route, version, schedules, buses in rows:
            assert version == 2
            rules = json.loads(schedules)
            assert len(rules) == 8
            assert [r['service_date'] for r in rules if r['kind'] == 'special' and r['is_suspended']] == [
                '2026-12-30', '2026-12-31', '2027-01-01', '2027-01-02', '2027-01-03']
            assert all(r['route_id'] == route for r in rules)
            assert db.execute('SELECT buses FROM timetable_revisions WHERE route_id=? AND version=1',
                              (route,)).fetchone()[0] == buses

        seed['buses'][0]['note'] = 'changed'
        route = seed['buses'][0]['route_id']
        db.executescript(import_sql(seed, {}))
        assert db.execute('SELECT count(*) FROM current_timetables WHERE version=3').fetchone()[0] == 1
        db.executescript(calendar_sql([]))
        assert db.execute('SELECT count(*) FROM current_timetables WHERE version=4 '
                          'AND json_array_length(schedules)=3').fetchone()[0] == 5
        history = db.execute('SELECT buses FROM timetable_revisions WHERE route_id=? ORDER BY version',
                             (route,)).fetchall()
        assert len(history) == 4
        assert history[0] == history[1] != history[2] == history[3]


@pytest.mark.parametrize('periods', [
    [{'from': '2027-02-29', 'to': '2027-03-01'}],
    [{'from': '2027-01-02', 'to': '2027-01-01'}],
    [{'from': '2026-12-30', 'to': '2027-01-01'}, {'from': '2027-01-01', 'to': '2027-01-02'}],
])
def test_bad_closures_are_rejected(periods):
    from Backend.cloudflare.publish import calendar_sql
    with pytest.raises(ValueError):
        calendar_sql(periods)


def test_legacy_calendar_cutover_keeps_previous_versions_readable():
    from Backend.cloudflare.publish import calendar_sql
    with closing(sqlite3.connect(':memory:')) as db:
        for migration in sorted(MIGRATIONS.glob('000[1-4]*.sql')):
            db.executescript(migration.read_text())
        db.execute("INSERT INTO timetable_revisions VALUES "
                   "('a-b', 3, 'A to B', 'a', 'b', '2026-01-01', '[{}]', '[]', '2026-03-16')")
        db.executescript((MIGRATIONS / '0005_service_calendar.sql').read_text())
        assert db.execute('SELECT version, schedules FROM current_timetables').fetchone() == (3, '[{}]')
        db.executescript(calendar_sql([]))
        assert db.execute('SELECT version, source_revised_on FROM current_timetables').fetchone() == (4, '2026-03-16')
        assert db.execute('SELECT version FROM timetable_revisions ORDER BY version').fetchall() == [(3,), (4,)]
        assert db.execute('SELECT count(*) FROM route_revisions').fetchone()[0] == 1


@pytest.mark.parametrize('value', [True, False, math.nan, math.inf, -math.inf, [], {}, b'x', 'a\0b'])
def test_values_without_a_safe_sql_form_are_rejected(value):
    with pytest.raises(ValueError):
        publish.sql_value(value)


@pytest.mark.parametrize('value, expected', [
    (None, 'NULL'), (0, '0'), (-3, '-3'), (35.5, '35.5'), ('', "''"), ("O'Hare", "'O''Hare'"),
])
def test_sql_values_are_encoded_by_type(value, expected):
    assert publish.sql_value(value) == expected


def test_json_values_reject_non_standard_numbers():
    with pytest.raises(ValueError):
        publish.json_value({'latitude': math.nan})


@pytest.mark.parametrize('key, field, value', [
    ('stops', 'latitude', True),
    ('stops', 'latitude', None),
    ('stops', 'latitude', '35.6'),
    ('stops', 'latitude', math.nan),
    ('stops', 'latitude', math.inf),
    ('stops', 'latitude', 90.1),
    ('stops', 'longitude', -180.1),
    ('stops', 'name', ' '),
    ('stops', 'nmae', 'typo'),
    ('routes', 'name', 5),
    ('routes', 'name', None),
    ('routes', 'source_revsied_on', '2026-03-16'),
    ('buses', 'note', 5),
    ('schedules', 'priority', None),
])
def test_invalid_entries_are_rejected(seed, key, field, value):
    seed[key][0][field] = value
    with pytest.raises(ValueError):
        import_sql(seed, {})


@pytest.mark.parametrize('key', ['stops', 'routes', 'schedules', 'buses'])
def test_duplicate_ids_and_missing_sections_are_rejected(seed, key):
    with pytest.raises(ValueError, match='IDs must be unique'):
        import_sql({**seed, key: seed[key] + seed[key][:1]}, {})
    del seed[key]
    with pytest.raises(ValueError, match='exactly these keys'):
        import_sql(seed, {})


def test_routes_without_trips_are_rejected(seed):
    route = seed['routes'][0]['id']
    seed['buses'] = [bus for bus in seed['buses'] if bus['route_id'] != route]
    with pytest.raises(ValueError, match=f"Routes without trips: .*{route}"):
        import_sql(seed, {})


@pytest.mark.parametrize('version', [True, '2', 2.0, 0, -1, None, math.nan])
def test_versions_must_be_positive_integers(seed, version):
    with pytest.raises(ValueError, match='version must be a positive integer'):
        import_sql(seed, {seed['routes'][0]['id']: version})


def test_input_order_does_not_create_new_versions(seed, published):
    before = publish.published_state(published)
    for key in ('stops', 'routes', 'schedules', 'buses'):
        random.Random(1).shuffle(seed[key])
        seed[key] = [dict(reversed(entry.items())) for entry in seed[key]]
    published.executescript(import_sql(seed, {}))
    assert publish.published_state(published) == before
    assert published.execute('SELECT count(*) FROM route_revisions').fetchone()[0] == len(seed['routes'])


def test_rejected_import_leaves_the_published_data_unchanged(seed, published):
    published.executescript(publish.calendar_sql([{'from': '2026-12-30', 'to': '2027-01-03'}]))
    before = publish.published_state(published)
    seed['stops'][0]['name'] = 'changed'
    seed['buses'][0]['note'] = 'changed'
    sql = import_sql(seed, {})
    # D1 wraps an import in its own transaction, so the file must not contain another one.
    assert 'BEGIN' not in sql and 'COMMIT' not in sql
    with pytest.raises(sqlite3.IntegrityError, match='calendar_mismatch'):
        published.executescript(sql)
    assert publish.published_state(published) == before


def test_api_export_can_be_imported_again(tmp_path, monkeypatch, seed, published):
    store = Database(tmp_path / 'api.sqlite3')
    base = 'http://127.0.0.1:8000/api/v1'
    catalog = {'schema_version': 1, 'routes': store.routes()}

    def respond(request, timeout):
        path = request.full_url.removeprefix(base + '/')
        if path == 'stops':
            body = {'stops': store.stops()}
        elif path == 'routes':
            body = catalog
        else:
            body = store.snapshot(path.removeprefix('timetables/'))
        return io.BytesIO(json.dumps(body).encode())

    monkeypatch.setattr(publish, 'urlopen', respond)
    before = publish.published_state(published)
    published.executescript(import_sql(*publish.download_seed(base)))
    assert publish.published_state(published) == before

    catalog['routes'][0]['version'] += 1
    with pytest.raises(ValueError, match='changed during export'):
        publish.download_seed(base)


@pytest.mark.parametrize('url', [
    'file:///etc', 'ftp://example.com/api', 'http://example.com/api/v1', 'http://localhost.example.com', 'example.com', '',
])
def test_export_accepts_only_https_or_a_local_api(monkeypatch, url):
    monkeypatch.setattr(publish, 'urlopen', lambda *_, **__: pytest.fail('must not connect'))
    with pytest.raises(ValueError, match='must use https'):
        publish.download_seed(url)


def test_dry_run_describes_changes_without_touching_the_source(seed, published):
    backup = '\n'.join(published.iterdump())
    assert all('unchanged (version 1)' in line for line in publish.dry_run(import_sql(seed, {}), backup))

    route = seed['routes'][0]
    trips = [bus for bus in seed['buses'] if bus['route_id'] == route['id']]
    trips[0]['note'] = 'changed'
    seed['buses'].remove(trips[1])
    seed['buses'].append({**trips[2], 'id': 'added-trip'})
    route['source_revised_on'] = '2026-12-01'
    # Trips include stop names, so a rename would change every trip that uses the stop.
    seed['stops'][0]['latitude'] = 35.5
    report = '\n'.join(publish.dry_run(import_sql(seed, {}), backup))
    assert f"{route['id']}: version 1 -> 2, {len(trips)} -> {len(trips)} trips" in report
    assert 'added: added-trip' in report
    assert f"changed: {trips[0]['id']}" in report
    assert f"removed: {trips[1]['id']}" in report
    assert '-> 2026-12-01' in report
    assert f"stop {seed['stops'][0]['id']}: " in report and ',35.5,' in report
    assert report.count('unchanged (version 1)') == len(seed['routes']) - 1

    closures = publish.dry_run(publish.calendar_sql([{'from': '2026-12-30', 'to': '2027-01-03'}]), backup)
    assert closures[0].startswith('calendar: ') and '2027-01-03' in closures[0]
    assert published.execute('SELECT max(version) FROM current_timetables').fetchone()[0] == 1


def test_failed_generation_does_not_replace_the_previous_output(tmp_path, monkeypatch, seed, published):
    source, backup, output = (tmp_path / name for name in ('seed.json', 'backup.sql', 'change.sql'))
    published.executescript(publish.calendar_sql([{'from': '2026-12-30', 'to': '2027-01-03'}]))
    backup.write_text('\n'.join(published.iterdump()))
    source.write_text(json.dumps(seed))
    output.write_text('previous')
    monkeypatch.setattr('sys.argv', ['publish', '--seed', str(source), '--output', str(output),
                                     '--dry-run', str(backup)])
    with pytest.raises(sqlite3.IntegrityError, match='calendar_mismatch'):
        publish.main()
    assert output.read_text() == 'previous'
