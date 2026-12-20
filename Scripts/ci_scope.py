"""Only known non-app paths may omit Xcode. Unknown paths fail safe."""
import json
import os
import subprocess


def tasks(paths):
    result = set()
    for path in paths:
        if path.startswith(('Backend/', 'docs/', '.github/workflows/security.yml',
                            '.github/workflows/timetable-api.yml')) or path.endswith('.md'):
            continue
        result.add('Build')
        if path.startswith(('BusTimeAppTests/', 'BusTimeWidgetExtension/')):
            result.add('Unit')
        else:
            result.add('Smoke')
    if 'Smoke' in result:
        result.discard('Unit')
    return sorted(result) or ['Source']


if __name__ == '__main__':
    base, head = os.environ['BASE'], os.environ['HEAD']
    selected = ['Build', 'Smoke']
    if base and set(base) != {'0'}:
        span = '...' if os.environ['GITHUB_EVENT_NAME'] == 'pull_request' else '..'
        diff = subprocess.check_output(['git', 'diff', '--name-only', '--no-renames', '-z',
                                        base + span + head])
        selected = tasks(os.fsdecode(diff).split('\0')[:-1])
    print("tasks=" + json.dumps(selected))
