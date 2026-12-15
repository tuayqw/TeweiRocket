#!/usr/bin/env bash
# 从官方源码构建 Libbox.xcframework（sing-box libbox，GPL-3.0-or-later）。
# 版本锁定：sing-box v1.13.14 + sagernet/gomobile v0.1.12 + Go 1.24.7（go.mod 要求）。
# 构建标签在上游 build_libbox 基础上精简：保留本 App 需要的
# gvisor / quic(Hysteria2) / utls(指纹与 Reality) / low_memory(扩展内存上限)，
# 去掉 tailscale / wireguard / naive / clash_api 等用不到的功能以减小体积。
# 需要在 macOS + Xcode 上运行。
set -euo pipefail

SINGBOX_VERSION="${SINGBOX_VERSION:-v1.13.14}"
GOMOBILE_VERSION="${GOMOBILE_VERSION:-v0.1.12}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK_DIR="${LIBBOX_WORK_DIR:-$ROOT_DIR/build/libbox-src}"
DEST_DIR="$ROOT_DIR/Frameworks"

echo "== 检查环境 =="
uname -a
go version
xcodebuild -version

echo "== 安装 gomobile $GOMOBILE_VERSION =="
export GOTOOLCHAIN=local
export PATH="$(go env GOPATH)/bin:$PATH"
go install "github.com/sagernet/gomobile/cmd/gomobile@$GOMOBILE_VERSION"
go install "github.com/sagernet/gomobile/cmd/gobind@$GOMOBILE_VERSION"
gomobile version || true

echo "== 拉取 sing-box $SINGBOX_VERSION（官方仓库） =="
rm -rf "$WORK_DIR"
mkdir -p "$(dirname "$WORK_DIR")"
git clone --depth 1 --branch "$SINGBOX_VERSION" \
  https://github.com/SagerNet/sing-box.git "$WORK_DIR"
cd "$WORK_DIR"
echo "sing-box commit: $(git rev-parse HEAD)"
grep '^go ' go.mod

echo "== gomobile bind（ios + iossimulator） =="
rm -rf Libbox.xcframework
gomobile bind -v \
  -target ios,iossimulator \
  -libname=box \
  -trimpath -buildvcs=false \
  -ldflags "-X github.com/sagernet/sing-box/constant.Version=${SINGBOX_VERSION#v} -X internal/godebug.defaultGODEBUG=multipathtcp=0 -s -w -buildid= -checklinkname=0" \
  -tags "with_gvisor,with_quic,with_utls,badlinkname,tfogo_checklinkname0,with_low_memory,grpcnotrace" \
  ./experimental/libbox

echo "== 安装到 Frameworks/ =="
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
