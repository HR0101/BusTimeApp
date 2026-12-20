#!/usr/bin/env python3
"""Deployment Target が全ターゲットの各ビルド構成と README の最低対応 iOS で一致しているか調べます。

PBXProject の既定値を継承しつつ、全 PBXNativeTarget の各ビルド構成（Debug / Release 等）で
実効 IPHONEOS_DEPLOYMENT_TARGET を解決し、全ターゲット・全構成が README の「iOS X.Y以降」と
一致していることを確認します。
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PBXPROJ = ROOT / "BusTimeApp.xcodeproj" / "project.pbxproj"
README = ROOT / "README.md"
EXPECTED_CONFIGURATIONS = {"Debug", "Release"}


def documented_minimum(text: str) -> str | None:
    match = re.search(r"^- iOS (\d+(?:\.\d+)?)以降\s*$", text, re.MULTILINE)
    if not match:
        return None
    version = match.group(1)
    return version if "." in version else version + ".0"


def _section(text: str, kind: str) -> str:
    match = re.search(
        rf"/\* Begin {re.escape(kind)} section \*/(.*?)/\* End {re.escape(kind)} section \*/",
        text,
        re.DOTALL,
    )
    return match.group(1) if match else ""


def _parse_blocks(section_text: str) -> dict[str, str]:
    blocks: dict[str, str] = {}
    pattern = re.compile(
        r"^\t\t([0-9A-Za-z]+)(?: /\*.*?\*/)? = \{(.*?)^\t\t\};",
        re.MULTILINE | re.DOTALL,
    )
    for match in pattern.finditer(section_text):
        blocks[match.group(1)] = match.group(2)
    return blocks


def _parse_id_list(body: str, key: str) -> list[str]:
    match = re.search(rf"\b{re.escape(key)} = \((.*?)\);", body, re.DOTALL)
    if not match:
        return []
    return re.findall(r"\b([0-9A-Za-z]+)\b(?: /\*.*?\*/)?\s*,", match.group(1))


def _unquote(raw: str) -> str:
    value = raw.strip()
    if len(value) >= 2 and value[0] == '"' and value[-1] == '"':
        return value[1:-1]
    return value


def _parse_build_configurations(text: str) -> dict[str, tuple[str, str | None]]:
    configs: dict[str, tuple[str, str | None]] = {}
    for cfg_id, body in _parse_blocks(_section(text, "XCBuildConfiguration")).items():
        name_match = re.search(r"^\t\t\tname = ([^;]+);", body, re.MULTILINE)
        if not name_match:
            continue
        name = _unquote(name_match.group(1))
        settings_match = re.search(
            r"\bbuildSettings = \{(.*?)^\t\t\t\};",
            body,
            re.MULTILINE | re.DOTALL,
        )
        deployment: str | None = None
        if settings_match:
            dep_match = re.search(
                r"\bIPHONEOS_DEPLOYMENT_TARGET = ([^;]+);",
                settings_match.group(1),
            )
            if dep_match:
                deployment = _unquote(dep_match.group(1))
        configs[cfg_id] = (name, deployment)
    return configs


def _parse_configuration_lists(text: str) -> dict[str, list[str]]:
    lists: dict[str, list[str]] = {}
    for list_id, body in _parse_blocks(_section(text, "XCConfigurationList")).items():
        lists[list_id] = _parse_id_list(body, "buildConfigurations")
    return lists


def check(pbxproj_text: str, readme_text: str) -> list[str]:
    errors: list[str] = []
    minimum = documented_minimum(readme_text)
    if minimum is None:
        errors.append("README に「- iOS X.Y以降」の最低対応バージョンがありません")

    projects = _parse_blocks(_section(pbxproj_text, "PBXProject"))
    native_targets = _parse_blocks(_section(pbxproj_text, "PBXNativeTarget"))
    config_lists = _parse_configuration_lists(pbxproj_text)
    build_configs = _parse_build_configurations(pbxproj_text)

    if len(projects) != 1:
        errors.append(f"PBXProject セクションを一意に解釈できません ({len(projects)} 件)")
        return errors

    _, project_body = next(iter(projects.items()))
    project_cfg_list_match = re.search(r"\bbuildConfigurationList = ([0-9A-Za-z]+)\b", project_body)
    if not project_cfg_list_match:
        errors.append("PBXProject に buildConfigurationList がありません")
        return errors

    project_cfg_list_id = project_cfg_list_match.group(1)
    if project_cfg_list_id not in config_lists:
        errors.append(f"PBXProject の XCConfigurationList ({project_cfg_list_id}) が見つかりません")
        return errors

    project_defaults: dict[str, str | None] = {}
    for cfg_id in config_lists[project_cfg_list_id]:
        if cfg_id not in build_configs:
            errors.append(f"PBXProject の XCBuildConfiguration ({cfg_id}) が見つかりません")
            continue
        cfg_name, deployment = build_configs[cfg_id]
        if cfg_name in project_defaults:
            errors.append(f"PBXProject に同名の構成 {cfg_name} が重複しています")
        project_defaults[cfg_name] = deployment
        if minimum is not None and deployment is not None and deployment != minimum:
            errors.append(
                f"Project ({cfg_name}) の IPHONEOS_DEPLOYMENT_TARGET は {deployment} です (期待値: {minimum})"
            )

    missing_proj_configs = sorted(EXPECTED_CONFIGURATIONS - set(project_defaults))
    if missing_proj_configs:
        errors.append(f"PBXProject に構成 {', '.join(missing_proj_configs)} がありません")

    target_ids = _parse_id_list(project_body, "targets")
    if not target_ids:
        errors.append("PBXProject の targets が空です")
        return errors

    extra_native = sorted(set(native_targets) - set(target_ids))
    if extra_native:
        errors.append(f"PBXProject.targets に未登録の PBXNativeTarget があります: {', '.join(extra_native)}")

    resolved_versions: set[str] = set()
    for target_id in target_ids:
        target_body = native_targets.get(target_id)
        if target_body is None:
            errors.append(f"PBXNativeTarget ({target_id}) が見つかりません")
            continue
        name_match = re.search(r"^\t\t\tname = ([^;]+);", target_body, re.MULTILINE)
        target_name = _unquote(name_match.group(1)) if name_match else target_id
        cfg_list_match = re.search(r"\bbuildConfigurationList = ([0-9A-Za-z]+)\b", target_body)
        if not cfg_list_match:
            errors.append(f"ターゲット {target_name} に buildConfigurationList がありません")
            continue
        cfg_list_id = cfg_list_match.group(1)
        cfg_ids = config_lists.get(cfg_list_id)
        if not cfg_ids:
            errors.append(f"ターゲット {target_name} の XCConfigurationList ({cfg_list_id}) が空または未定義です")
            continue

        seen_configs: set[str] = set()
        for cfg_id in cfg_ids:
            if cfg_id not in build_configs:
                errors.append(f"ターゲット {target_name} の XCBuildConfiguration ({cfg_id}) が見つかりません")
                continue
            cfg_name, target_dep = build_configs[cfg_id]
            if cfg_name in seen_configs:
                errors.append(f"ターゲット {target_name} に同名の構成 {cfg_name} が重複しています")
            seen_configs.add(cfg_name)
            effective = target_dep if target_dep is not None else project_defaults.get(cfg_name)
            if effective is None:
                errors.append(
                    f"ターゲット {target_name} ({cfg_name}) に実効 IPHONEOS_DEPLOYMENT_TARGET がありません"
                )
                continue
            resolved_versions.add(effective)
            if minimum is not None and effective != minimum:
                errors.append(
                    f"ターゲット {target_name} ({cfg_name}) の Deployment Target は {effective} です (期待値: {minimum})"
                )

        missing_target_configs = sorted(EXPECTED_CONFIGURATIONS - seen_configs)
        if missing_target_configs:
            errors.append(
                f"ターゲット {target_name} に構成 {', '.join(missing_target_configs)} がありません"
            )

    if len(resolved_versions) > 1:
        errors.append(f"Deployment Target が揃っていません: {', '.join(sorted(resolved_versions))}")

    return errors


def main() -> int:
    errors = check(PBXPROJ.read_text(encoding="utf-8"), README.read_text(encoding="utf-8"))
    for error in errors:
        print(f"error: {error}", file=sys.stderr)
    if not errors:
        print("Deployment Target は全ターゲットの各構成と README で一致しています")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
