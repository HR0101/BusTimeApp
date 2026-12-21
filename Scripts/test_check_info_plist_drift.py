import plistlib
import unittest

from check_info_plist_drift import DEBUG_PLIST, PBXPROJ, RELEASE_PLIST, check, check_plists


class InfoPlistDriftTests(unittest.TestCase):
    def test_real_project_passes(self):
        self.assertEqual(
            check(
                RELEASE_PLIST.read_bytes(),
                DEBUG_PLIST.read_bytes(),
                PBXPROJ.read_text(encoding="utf-8"),
            ),
            [],
        )

    def test_release_with_ats_fails(self):
        rel = plistlib.loads(RELEASE_PLIST.read_bytes())
        rel["NSAppTransportSecurity"] = {"NSAllowsLocalNetworking": True}
        errors = check_plists(plistlib.dumps(rel), DEBUG_PLIST.read_bytes())
        self.assertTrue(any("Release" in e for e in errors))

    def test_non_ats_key_drift_fails(self):
        dbg = plistlib.loads(DEBUG_PLIST.read_bytes())
        dbg["TimetableAPIBaseURL"] = "https://example.invalid/api/v1"
        errors = check_plists(RELEASE_PLIST.read_bytes(), plistlib.dumps(dbg))
        self.assertTrue(any("NSAppTransportSecurity 以外の差分" in e for e in errors))

    def test_unexpected_debug_ats_value_fails(self):
        dbg = plistlib.loads(DEBUG_PLIST.read_bytes())
        dbg["NSAppTransportSecurity"] = {"NSAllowsArbitraryLoads": True}
        errors = check_plists(RELEASE_PLIST.read_bytes(), plistlib.dumps(dbg))
        self.assertTrue(any("Debug" in e for e in errors))


if __name__ == "__main__":
    unittest.main()
