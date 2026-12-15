#!/usr/bin/env bash
# 从官方源码构建 Libbox.xcframework（sing-box libbox，GPL-3.0-or-later）。
# 版本锁定：sing-box v1.13.14 + sagernet/gomobile v0.1.12 + Go 1.24.7（go.mod 要求）。
# 构建标签在上游 build_libbox 基础上精简：保留本 App 需要的
# gvisor / quic(Hysteria2) / utls(指纹与 Reality) / low_memory(扩展内存上限)，
# 去掉 tailscale / wireguard / naive / clash_api 等用不到的功能以减小体积。
# 需要在 macOS + Xcode 上运行。
#
# 2026-12-15 首跑 CI 在本步骤 14 秒内失败且日志需登录才能看，故加：
# - 全程 tee 到 build/libbox.log（workflow 失败时上传 build/*.log）
# - 失败时用 ::error:: annotation 把日志尾部暴露出来（公开 API 可读）
# - go install / git clone / go mod download 网络类操作自动重试 3 次
set -Eeuo pipefail

SINGBOX_VERSION="${SINGBOX_VERSION:-v1.13.14}"
GOMOBILE_VERSION="${GOMOBILE_VERSION:-v0.1.12}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK_DIR="${LIBBOX_WORK_DIR:-$ROOT_DIR/build/libbox-src}"
DEST_DIR="$ROOT_DIR/Frameworks"
LOG_FILE="$ROOT_DIR/build/libbox.log"

mkdir -p "$ROOT_DIR/build"
: > "$LOG_FILE"
exec > >(tee -a "$LOG_FILE") 2>&1

on_error() {
  local rc=$?
  sleep 1 # 等 tee 把日志刷完
  echo "== build-libbox 失败，退出码 $rc，日志尾部 =="
  tail -n 30 "$LOG_FILE" || true
  # GitHub annotation（公开 API 可读，无需登录下载日志）
  local tail_text
  tail_text="$(tail -n 6 "$LOG_FILE" | tr '\n' ' ' | cut -c1-800 | sed 's/%/%25/g')"
  echo "::error title=build-libbox failed rc=$rc::$tail_text"
  exit "$rc"
}
trap on_error ERR

retry() {
  local attempt=1
  until "$@"; do
    if [ "$attempt" -ge 3 ]; then
      echo "重试 3 次仍失败：$*"
      return 1
    fi
    attempt=$((attempt + 1))
    echo "失败，5 秒后重试（第 $attempt 次）：$*"
    sleep 5
  done
}

stage() { echo "== [$(date '+%H:%M:%S')] $* =="; }

stage "检查环境"
uname -a
go version
xcodebuild -version
xcode-select -p || true
xcrun --sdk iphoneos --find clang
xcrun --sdk iphoneos --show-sdk-path
go env GOPATH GOMODCACHE GOPROXY GOTOOLCHAIN

stage "安装 gomobile $GOMOBILE_VERSION"
export GOTOOLCHAIN=local
export GOPROXY="${GOPROXY:-https://proxy.golang.org,direct}"
export PATH="$(go env GOPATH)/bin:$PATH"
retry go install "github.com/sagernet/gomobile/cmd/gomobile@$GOMOBILE_VERSION"
retry go install "github.com/sagernet/gomobile/cmd/gobind@$GOMOBILE_VERSION"
command -v gomobile
command -v gobind
gomobile version || true

stage "拉取 sing-box $SINGBOX_VERSION（官方仓库）"
mkdir -p "$(dirname "$WORK_DIR")"
clone_singbox() {
  rm -rf "$WORK_DIR"
  git clone --depth 1 --branch "$SINGBOX_VERSION" \
    https://github.com/SagerNet/sing-box.git "$WORK_DIR"
}
retry clone_singbox
cd "$WORK_DIR"
echo "sing-box commit: $(git rev-parse HEAD)"
grep '^go ' go.mod

stage "预下载 sing-box 依赖模块"
retry go mod download

stage "gomobile bind（ios + iossimulator）"
rm -rf Libbox.xcframework
gomobile bind -v \
  -target ios,iossimulator \
  -libname=box \
  -trimpath -buildvcs=false \
  -ldflags "-X github.com/sagernet/sing-box/constant.Version=${SINGBOX_VERSION#v} -X internal/godebug.defaultGODEBUG=multipathtcp=0 -s -w -buildid= -checklinkname=0" \
  -tags "with_gvisor,with_quic,with_utls,badlinkname,tfogo_checklinkname0,with_low_memory,grpcnotrace" \
  ./experimental/libbox

stage "安装到 Frameworks/"
mkdir -p "$DEST_DIR"
rm -rf "$DEST_DIR/Libbox.xcframework"
cp -R Libbox.xcframework "$DEST_DIR/Libbox.xcframework"
ls -la "$DEST_DIR/Libbox.xcframework"
# 打印生成的 ObjC 协议头，方便核对 Swift 签名（CI 日志里可查）
HEADER="$(find "$DEST_DIR/Libbox.xcframework" -name 'Libbox.objc.h' | head -n 1 || true)"
if [ -n "$HEADER" ]; then
  echo "== Libbox.objc.h 中的平台接口协议 =="
  sed -n '/@protocol LibboxPlatformInterface /,/^@end/p;/@protocol LibboxCommandServerHandler /,/^@end/p' "$HEADER" || true
fi
echo "完成：$DEST_DIR/Libbox.xcframework"
