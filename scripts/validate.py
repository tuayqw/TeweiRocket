#!/usr/bin/env python3
"""本地静态校验：plist/entitlements/YAML/JSON 语法、关键一致性。
用法：python3 scripts/validate.py
"""
import json
import pathlib
import plistlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
failures = []


def check(name, condition, detail=""):
    print(("PASS " if condition else "FAIL ") + name + (f" {detail}" if detail and not condition else ""))
    if not condition:
        failures.append(name)


# plist / entitlements
for rel in [
    "PacketTunnel/Info.plist",
    "TeweiRocket/TeweiRocket.entitlements",
    "PacketTunnel/PacketTunnel.entitlements",
]:
    path = ROOT / rel
    try:
        with path.open("rb") as fh:
            plistlib.load(fh)
        check(f"plist 语法 {rel}", True)
    except Exception as exc:  # noqa: BLE001
        check(f"plist 语法 {rel}", False, str(exc))

# entitlements 内容
for rel in ["TeweiRocket/TeweiRocket.entitlements", "PacketTunnel/PacketTunnel.entitlements"]:
    with (ROOT / rel).open("rb") as fh:
        data = plistlib.load(fh)
    check(
        f"entitlements 权限 {rel}",
        data.get("com.apple.developer.networking.networkextension") == ["packet-tunnel-provider"]
        and "com.apple.security.application-groups" not in data,
    )

# YAML
try:
    import yaml

    for rel in ["project.yml", ".github/workflows/build-ipa.yml"]:
        with (ROOT / rel).open(encoding="utf-8") as fh:
            yaml.safe_load(fh)
        check(f"YAML 语法 {rel}", True)
    with (ROOT / "project.yml").open(encoding="utf-8") as fh:
        project = yaml.safe_load(fh)
    targets = project.get("targets", {})
    check("project.yml 含主 App 与扩展", "TeweiRocket" in targets and "PacketTunnel" in targets)
    app_deps = str(targets.get("TeweiRocket", {}).get("dependencies", []))
    check("project.yml 主 App 嵌入扩展与 Libbox", "PacketTunnel" in app_deps and "Libbox" in app_deps)
except ImportError:
    print("SKIP YAML 检查（未安装 PyYAML）")

# JSON
for rel in [
    "TeweiRocket/Assets.xcassets/Contents.json",
    "TeweiRocket/Assets.xcassets/AppIcon.appiconset/Contents.json",
]:
    try:
        json.loads((ROOT / rel).read_text(encoding="utf-8"))
        check(f"JSON 语法 {rel}", True)
    except Exception as exc:  # noqa: BLE001
        check(f"JSON 语法 {rel}", False, str(exc))

# 一致性：无 App Group 变体（entitlements 不含 application-groups，
# 避免描述文件未授予 App Groups 时 iOS 拒绝安装）；代码保留 group id
# 仅作 containerURL 回退探测，nil 时走沙盒/providerConfiguration。
shared = (ROOT / "Shared/ProxyNode.swift").read_text(encoding="utf-8")
project_yml = (ROOT / "project.yml").read_text(encoding="utf-8")
check("无 App Group entitlement", "application-groups" not in project_yml)
check("Bundle ID 一致",
      "cn.teweikj.teweirocket" in shared and "cn.teweikj.teweirocket.PacketTunnel" in project_yml)
check("相机权限文案", "NSCameraUsageDescription" in project_yml)
# XcodeGen 会按 project.yml 的 entitlements.properties 重写 .entitlements；
# 缺 properties 时写空 plist（build 12-16 空权限根因），必须两处都在。
check("project.yml entitlements properties 两处", project_yml.count("packet-tunnel-provider") >= 2)

# 关键文件存在
for rel in [
    "TeweiRocket/TeweiRocketApp.swift",
    "TeweiRocket/Views/DashboardView.swift",
    "TeweiRocket/Views/ProxyListView.swift",
    "TeweiRocket/Views/ProfilesView.swift",
    "TeweiRocket/Views/ToolsView.swift",
    "TeweiRocket/Views/QRImportView.swift",
    "PacketTunnel/PacketTunnelProvider.swift",
    "PacketTunnel/ExtensionPlatformInterface.swift",
    "scripts/build-libbox.sh",
    ".github/workflows/build-ipa.yml",
    "Tests/ParserTests/main.swift",
    "README.md",
    "THIRD_PARTY_NOTICES.md",
]:
    check(f"文件存在 {rel}", (ROOT / rel).is_file())

# 四栏导航文案
app_swift = (ROOT / "TeweiRocket/TeweiRocketApp.swift").read_text(encoding="utf-8")
check("四栏导航 仪表盘/代理/配置/工具",
      all(word in app_swift for word in ["仪表盘", "代理", "配置", "工具"]))

print()
if failures:
    print(f"校验失败 {len(failures)} 项：{failures}")
    sys.exit(1)
print("全部校验通过")
