import unittest
from pathlib import Path

from check_deployment_target import PBXPROJ, README as REAL_README, check

DOC = "- iOS 18.0以降\n"


def make_pbxproj(
    project_configs: dict[str, str | None] | None = None,
    targets: dict[str, dict[str, str | None]] | None = None,
    unlisted_target: tuple[str, dict[str, str | None]] | None = None,
) -> str:
    if project_configs is None:
        project_configs = {"Debug": "18.0", "Release": "18.0"}
    if targets is None:
        targets = {
            "BusTimeApp": {"Debug": "18.0", "Release": "18.0"},
            "BusTimeAppTests": {"Debug": "18.0", "Release": "18.0"},
            "BusTimeAppUITests": {"Debug": None, "Release": None},
            "BusTimeWidgetExtension": {"Debug": "18.0", "Release": "18.0"},
        }

    cfg_blocks: list[str] = []
    list_blocks: list[str] = []
    target_blocks: list[str] = []
    counter = 0

    def next_id(prefix: str) -> str:
        nonlocal counter
        counter += 1
        return f"{prefix}{counter:04d}"

    def add_cfg_list(owner: str, cfgs: dict[str, str | None]) -> str:
        cfg_ids: list[str] = []
        for cfg_name, dep in cfgs.items():
            cid = next_id("CFG")
            cfg_ids.append(cid)
            dep_line = f"\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = {dep};\n" if dep is not None else ""
            cfg_blocks.append(
                f"\t\t{cid} /* {cfg_name} */ = {{\n"
                f"\t\t\tisa = XCBuildConfiguration;\n"
                f"\t\t\tbuildSettings = {{\n"
                f"{dep_line}"
                f"\t\t\t\tSDKROOT = iphoneos;\n"
                f"\t\t\t}};\n"
                f"\t\t\tname = {cfg_name};\n"
                f"\t\t}};\n"
            )
        lid = next_id("LST")
        joined = "".join(f"\t\t\t\t{cid} /* cfg */,\n" for cid in cfg_ids)
        list_blocks.append(
            f"\t\t{lid} /* Build configuration list for {owner} */ = {{\n"
            f"\t\t\tisa = XCConfigurationList;\n"
            f"\t\t\tbuildConfigurations = (\n"
            f"{joined}"
            f"\t\t\t);\n"
            f"\t\t\tdefaultConfigurationName = Release;\n"
            f"\t\t}};\n"
        )
        return lid

    proj_list_id = add_cfg_list("PBXProject", project_configs)
    target_ids: list[str] = []

    all_targets = list(targets.items())
    for tname, tcfgs in all_targets:
        tid = next_id("TGT")
        target_ids.append(tid)
        tlid = add_cfg_list(tname, tcfgs)
        target_blocks.append(
            f"\t\t{tid} /* {tname} */ = {{\n"
            f"\t\t\tisa = PBXNativeTarget;\n"
            f"\t\t\tbuildConfigurationList = {tlid} /* Build configuration list */;\n"
            f"\t\t\tname = {tname};\n"
            f"\t\t}};\n"
        )

    if unlisted_target is not None:
        utname, utcfgs = unlisted_target
        utid = next_id("TGT")
        utlid = add_cfg_list(utname, utcfgs)
        target_blocks.append(
            f"\t\t{utid} /* {utname} */ = {{\n"
            f"\t\t\tisa = PBXNativeTarget;\n"
            f"\t\t\tbuildConfigurationList = {utlid} /* Build configuration list */;\n"
            f"\t\t\tname = {utname};\n"
            f"\t\t}};\n"
        )

    targets_joined = "".join(f"\t\t\t\t{tid} /* target */,\n" for tid in target_ids)
    proj_block = (
        f"\t\tPRJ0001 /* Project object */ = {{\n"
        f"\t\t\tisa = PBXProject;\n"
        f"\t\t\tbuildConfigurationList = {proj_list_id} /* Build configuration list */;\n"
        f"\t\t\ttargets = (\n"
        f"{targets_joined}"
        f"\t\t\t);\n"
        f"\t\t}};\n"
    )

    return (
        "// !$*UTF8*$!\n{\n\tobjects = {\n"
        "/* Begin PBXNativeTarget section */\n"
        + "".join(target_blocks)
        + "/* End PBXNativeTarget section */\n"
        "/* Begin PBXProject section */\n"
        + proj_block
        + "/* End PBXProject section */\n"
        "/* Begin XCBuildConfiguration section */\n"
        + "".join(cfg_blocks)
        + "/* End XCBuildConfiguration section */\n"
        "/* Begin XCConfigurationList section */\n"
        + "".join(list_blocks)
        + "/* End XCConfigurationList section */\n"
        "\t};\n}\n"
    )


class DeploymentTargetTests(unittest.TestCase):
    def test_real_project_passes(self):
        self.assertEqual(
            check(PBXPROJ.read_text(encoding="utf-8"), REAL_README.read_text(encoding="utf-8")),
            [],
        )

    def test_consistent_with_inherited_target_passes(self):
        self.assertEqual(check(make_pbxproj(), DOC), [])

    def test_single_configuration_drift_fails(self):
        errors = check(
            make_pbxproj(
                targets={
                    "BusTimeApp": {"Debug": "18.0", "Release": "18.0"},
                    "BusTimeWidgetExtension": {"Debug": "18.0", "Release": "27.0"},
                }
            ),
            DOC,
        )
        self.assertTrue(any("BusTimeWidgetExtension (Release)" in e for e in errors), errors)

    def test_missing_effective_deployment_target_fails(self):
        # Even if 4+ explicit settings exist elsewhere, a target configuration without an effective
        # deployment target (neither target-level nor project-level) must fail.
        errors = check(
            make_pbxproj(
                project_configs={"Debug": "18.0", "Release": None},
                targets={
                    "BusTimeApp": {"Debug": "18.0", "Release": "18.0"},
                    "BusTimeAppTests": {"Debug": "18.0", "Release": "18.0"},
                    "BusTimeWidgetExtension": {"Debug": "18.0", "Release": "18.0"},
                    "BusTimeAppUITests": {"Debug": None, "Release": None},
                },
            ),
            DOC,
        )
        self.assertTrue(any("BusTimeAppUITests (Release)" in e for e in errors), errors)

    def test_project_default_drift_detected_even_when_targets_override(self):
        errors = check(
            make_pbxproj(
                project_configs={"Debug": "18.0", "Release": "27.0"},
                targets={
                    "BusTimeApp": {"Debug": "18.0", "Release": "18.0"},
                    "BusTimeWidgetExtension": {"Debug": "18.0", "Release": "18.0"},
                },
            ),
            DOC,
        )
        self.assertTrue(any("Project (Release)" in e for e in errors), errors)

    def test_missing_release_configuration_on_target_fails(self):
        errors = check(
            make_pbxproj(
                targets={
                    "BusTimeApp": {"Debug": "18.0"},
                }
            ),
            DOC,
        )
        self.assertTrue(any("Release" in e and "BusTimeApp" in e for e in errors), errors)

    def test_unlisted_native_target_fails(self):
        errors = check(
            make_pbxproj(
                unlisted_target=("OrphanExtension", {"Debug": "27.0", "Release": "27.0"}),
            ),
            DOC,
        )
        self.assertTrue(any("未登録の PBXNativeTarget" in e for e in errors), errors)

    def test_readme_mismatch_fails(self):
        errors = check(make_pbxproj(), "- iOS 17.0以降\n")
        self.assertTrue(errors)

    def test_missing_readme_minimum_fails(self):
        errors = check(make_pbxproj(), "no version")
        self.assertTrue(any("README" in e for e in errors), errors)


if __name__ == "__main__":
    unittest.main()
