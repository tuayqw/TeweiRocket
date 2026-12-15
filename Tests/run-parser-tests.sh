#!/usr/bin/env bash
# 用 swiftc 编译 Foundation-only 的解析器 + 测试并运行。
# macOS 上有 Xcode 时可直接跑；Linux 需先装 Swift 工具链。
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"
SWIFTC="${SWIFTC:-swiftc}"
"$SWIFTC" -O \
  Shared/ProxyNode.swift \
  Shared/NodeLinkParser.swift \
  Shared/SingBoxConfigBuilder.swift \
  Tests/ParserTests/main.swift \
  -o /tmp/tewei-parser-tests
/tmp/tewei-parser-tests
