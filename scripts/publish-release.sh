#!/bin/bash
# Publish a GitHub Release with the unsigned IPA, its SHA-256 file and a
# source archive, using the gh CLI preinstalled on GitHub macOS runners.
# Requires GH_TOKEN in the environment and workflow permissions
# "contents: write".
# NOTE: macOS bash 3.2 + set -u mangles non-ASCII text adjacent to
# variables; brace every variable expansion, especially before Chinese
# punctuation. Keep this script bash 3.2 compatible (no associative
# arrays, no ${var^^}, no mapfile).
set -uo pipefail

mkdir -p build
LOG_FILE="build/publish-release.log"
: > "${LOG_FILE}"

fail() {
  local status="${1}"
  echo "::error::publish-release failed with exit code ${status}; key lines follow"
  grep -E "error|Error|ERROR|failed|Failed|HTTP [0-9]{3}" "${LOG_FILE}" | sort -u | head -n 20 | while IFS= read -r line; do
    esc=$(printf '%s' "${line}" | sed 's/%/%25/g')
    echo "::error::${esc}"
  done
  echo "----- last 40 lines of ${LOG_FILE} -----"
  tail -n 40 "${LOG_FILE}"
  exit "${status}"
}

main() {
  set -e

  # Version: read MARKETING_VERSION from project.yml, fall back to 1.0.0.
  VERSION=$(sed -n 's/^[[:space:]]*MARKETING_VERSION:[[:space:]]*"\{0,1\}\([0-9][0-9.]*\)"\{0,1\}.*/\1/p' project.yml | head -n 1)
  if [ -z "${VERSION}" ]; then
    VERSION="1.0.0"
  fi
  RUN_NUMBER="${GITHUB_RUN_NUMBER:-0}"
  TAG="v${VERSION}-build.${RUN_NUMBER}"
  TITLE="特威火箭 Tewei Rocket v${VERSION} (build ${RUN_NUMBER})"
  echo "::notice::publishing release ${TAG}"

  for f in TeweiRocket-unsigned.ipa TeweiRocket-unsigned.ipa.sha256; do
    if [ ! -f "${f}" ]; then
      echo "error: missing required file ${f}" >&2
      return 1
    fi
  done
  if [ -z "${GH_TOKEN:-}" ]; then
    echo "error: GH_TOKEN is not set" >&2
    return 1
  fi
  command -v gh >/dev/null
  gh --version | head -n 1

  # Source archive of the exact commit that was built. actions/checkout
  # default fetch-depth 1 still has HEAD locally, so git archive works.
  git archive --format=zip --prefix=TeweiRocket-source/ -o TeweiRocket-source.zip HEAD
  ls -lh TeweiRocket-unsigned.ipa TeweiRocket-unsigned.ipa.sha256 TeweiRocket-source.zip

  NOTES_FILE=$(mktemp "${TMPDIR:-/tmp}/teweirocket-release-notes.XXXXXX")
  cat > "${NOTES_FILE}" <<EOF
# 特威火箭 Tewei Rocket v${VERSION} (build ${RUN_NUMBER})

原创 iOS 代理客户端，FlClash 风格界面（仪表盘 / 代理 / 配置 / 工具），基于 sing-box 核心。

## 下载文件

- \`TeweiRocket-unsigned.ipa\`：未签名 IPA
- \`TeweiRocket-unsigned.ipa.sha256\`：IPA 的 SHA-256 校验值
- \`TeweiRocket-source.zip\`：与本次构建对应的完整源码包

## 安装说明（重要）

这是**未签名** IPA，不能直接安装，必须先用自己的证书签名：

- 证书必须带 **Network Extension（网络扩展）/ Personal VPN** 权限；免费 Apple ID 签不了 Packet Tunnel 权限，装上也连不了。
- 签名时扩展 appex 要一并签，并保留原有 entitlements（权限），不要剥离。
- 首次连接时系统会弹出 VPN 配置允许提示，点允许。

## 功能简介

- 导入方式：扫码、订阅 URL、文件、粘贴、手动填写
- 支持协议：vmess、vless、Shadowsocks (ss)、trojan、socks5、http/https、hysteria2；也可导入 Shadowrocket conf、Clash YAML proxies、sing-box JSON
- 模式：规则 / 全局 / 直连

## 源码与许可

源码包为本次构建对应提交的完整源码（含构建脚本与 GitHub Actions workflow）。
核心 sing-box 以 GPL-3.0-or-later 许可发布，第三方许可说明见源码包内 \`THIRD_PARTY_NOTICES.md\`；再分发时请遵守相应许可义务。
EOF

  if gh release view "${TAG}" >/dev/null 2>&1; then
    echo "release ${TAG} already exists; updating notes and re-uploading assets"
    gh release edit "${TAG}" --title "${TITLE}" --notes-file "${NOTES_FILE}"
    gh release upload "${TAG}" \
      TeweiRocket-unsigned.ipa \
      TeweiRocket-unsigned.ipa.sha256 \
      TeweiRocket-source.zip \
      --clobber
  else
    # --target pins the new tag to the built commit when the tag does
    # not exist yet; if the tag already exists GitHub reuses it.
    gh release create "${TAG}" \
      TeweiRocket-unsigned.ipa \
      TeweiRocket-unsigned.ipa.sha256 \
      TeweiRocket-source.zip \
      --title "${TITLE}" \
      --notes-file "${NOTES_FILE}" \
      --target "${GITHUB_SHA:-HEAD}"
  fi

  rm -f "${NOTES_FILE}"
  echo "::notice::release ${TAG} published"
  gh release view "${TAG}" --json url --jq .url || true
}

main 2>&1 | tee "${LOG_FILE}"
status=${PIPESTATUS[0]}
if [ "${status}" -ne 0 ]; then
  fail "${status}"
fi
