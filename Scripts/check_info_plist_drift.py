#!/usr/bin/env python3
"""Release / Debug の Info.plist 差分と BusTimeApp の INFOPLIST_FILE 設定を検査します。"""
import plistlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RELEASE_PLIST = ROOT / "BusTimeApp-Info.plist"
DEBUG_PLIST = ROOT / "BusTimeApp-Debug-Info.plist"
PBXPROJ = ROOT / "BusTimeApp.xcodeproj" / "project.pbxproj"

ATS_KEY = "NSAppTransportSecurity"
EXPECTED_DEBUG_ATS = {"NSAllowsLocalNetworking": True}


def check_plists(release_bytes: bytes, debug_bytes: bytes) -> list[str]:
    errors: list[str] = []
    release_data = plistlib.loads(release_bytes)
    debug_data = plistlib.loads(debug_bytes)

    if ATS_KEY in release_data:
        errors.append("Release 用 BusTimeApp-Info.plist に NSAppTransportSecurity が含まれています")

    if debug_data.get(ATS_KEY) != EXPECTED_DEBUG_ATS:
        errors.append(
            f"Debug 用 BusTimeApp-Debug-Info.plist の {ATS_KEY} が期待値 {EXPECTED_DEBUG_ATS} と一致しません"
        )

    debug_without_ats = {k: v for k, v in debug_data.items() if k != ATS_KEY}
    if release_data != debug_without_ats:
        errors.append(
            "BusTimeApp-Info.plist と BusTimeApp-Debug-Info.plist に NSAppTransportSecurity 以外の差分があります"
        )

    return errors


def check_pbxproj(pbxproj_text: str) -> list[str]:
    errors: list[str] = []
    target_match = re.search(
        r"/\* Begin PBXNativeTarget section \*/(.*?)/\* End PBXNativeTarget section \*/",
        pbxproj_text,
        re.DOTALL,
    )
    app_list_match = re.search(
        r"buildConfigurationList = ([0-9A-Za-z]+)[^;]*;\s*buildPhases =.*?name = BusTimeApp;",
        target_match.group(1) if target_match else "",
        re.DOTALL,
    )
    if not app_list_match:
        return ["PBXNativeTarget から BusTimeApp の buildConfigurationList を特定できません"]

    list_id = app_list_match.group(1)
    list_match = re.search(
        rf"^\t\t{re.escape(list_id)}\b[^\n]* = \{{.*?buildConfigurations = \((.*?)\);",
        pbxproj_text,
        re.MULTILINE | re.DOTALL,
    )
    if not list_match:
        return [f"XCConfigurationList ({list_id}) が見つかりません"]

    cfg_ids = re.findall(r"\b([0-9A-Za-z]+)\b(?: /\*.*?\*/)?\s*,", list_match.group(1))
    resolved: dict[str, str] = {}
    for cfg_id in cfg_ids:
        block_match = re.search(
            rf"^\t\t{re.escape(cfg_id)}(?: /\*.*?\*/)? = \{{(.*?)^\t\t\}};",
            pbxproj_text,
            re.MULTILINE | re.DOTALL,
        )
        if not block_match:
            continue
        body = block_match.group(1)
        name_m = re.search(r"^\t\t\tname = ([^;]+);", body, re.MULTILINE)
        plist_m = re.search(r"\bINFOPLIST_FILE = ([^;]+);", body)
        if name_m and plist_m:
            resolved[name_m.group(1).strip().strip('"')] = plist_m.group(1).strip().strip('"')

    expected = {
        "Debug": "BusTimeApp-Debug-Info.plist",
        "Release": "BusTimeApp-Info.plist",
    }
    if resolved != expected:
        errors.append(f"BusTimeApp の INFOPLIST_FILE 設定が期待値 {expected} と一致しません: {resolved}")
    return errors


def check(release_bytes: bytes, debug_bytes: bytes, pbxproj_text: str) -> list[str]:
    return check_plists(release_bytes, debug_bytes) + check_pbxproj(pbxproj_text)


def main() -> int:
    errors = check(
        RELEASE_PLIST.read_bytes(),
        DEBUG_PLIST.read_bytes(),
        PBXPROJ.read_text(encoding="utf-8"),
    )
    for err in errors:
        print(f"error: {err}", file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
