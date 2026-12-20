import json
import sqlite3
from contextlib import closing
from pathlib import Path

import pytest

from Backend.cloudflare.publish import DEFAULT_SEED, import_sql


MIGRATIONS = Path(__file__).with_name('migrations')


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
