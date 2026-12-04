"""Generate the iOS test fixture from the server's canonical seed."""
import json
from datetime import datetime, timezone
from pathlib import Path
from tempfile import TemporaryDirectory

from .database import Database


def main():
    fixture = Path(__file__).resolve().parents[1] / 'BusTimeAppTests/Fixtures/timetableSeed.json'
    fixed_time = datetime(2026, 10, 9, tzinfo=timezone.utc)
    with TemporaryDirectory() as temp:
        db = Database(Path(temp) / 'fixture.sqlite3', now=lambda: fixed_time)
        snapshots = [db.snapshot(route['id']) for route in db.routes()]
    fixture.write_text(json.dumps({'snapshots': snapshots}, ensure_ascii=False, indent=2) + '\n')
    print(f'Generated {sum(len(route["buses"]) for route in snapshots)} trips across {len(snapshots)} routes')


if __name__ == '__main__':
    main()
