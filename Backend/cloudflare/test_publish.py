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
