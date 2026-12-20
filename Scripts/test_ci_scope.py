import unittest
from ci_scope import tasks


class ScopeTests(unittest.TestCase):
    def test_backend_and_docs(self):
        self.assertEqual(tasks(['Backend/cloudflare/worker.mjs', 'README.md']), ['Source'])

    def test_widget_and_unit(self):
        self.assertEqual(tasks(['BusTimeWidgetExtension/Widget.swift', 'BusTimeAppTests/Test.swift']),
                         ['Build', 'Unit'])

    def test_mixed_and_unknown(self):
        for path in ['BusTimeApp/ContentView.swift', 'BusTimeApp/Shared/BusSchedule.swift',
                     'BusTimeApp.xcodeproj/project.pbxproj', '.github/workflows/ci.yml', 'NewFile']:
            self.assertEqual(tasks(['Backend/seed.json', 'BusTimeAppTests/Test.swift', path]),
                             ['Build', 'Smoke'])


if __name__ == '__main__':
    unittest.main()
