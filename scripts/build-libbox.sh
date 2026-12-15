#!/usr/bin/env bash
# 从官方源码构建 Libbox.xcframework（sing-box libbox，GPL-3.0-or-later）。
# 版本锁定：sing-box v1.13.14 + sagernet/gomobile v0.1.12 + Go 1.24.7（go.mod 要求）。
# 构建标签在上游 build_libbox 基础上精简：保留本 App 需要的
# gvisor / quic(Hysteria2) / utls(指纹与 Reality) / low_memory(扩展内存上限)，
# 去掉 tailscale / wireguard / naive / clash_api 等用不到的功能以减小体积。
# 需要在 macOS + Xcode 上运行。
#
# 诊断通道（2026-12-15 两轮 CI 均在本步骤 ~12 秒失败且无公开日志）：
# - 不用 exec > >(tee) 进程替换（macOS 自带 bash 3.2 上不可靠，
#   上一版的 ::error:: annotation 和 build/*.log 都没产生）；
#   改为 main 函数输出经管道 tee 到 build/libbox.log，
#   失败时由父 shell 直接向 stdout 输出 ::error:: annotation
#   （公开 API 可读，无需登录下载日志）。
# - 每个阶段发一条 ::notice:: 标记，annotations API 可见进度。
# - set -x 全程跟踪，失败日志尾部能定位到具体命令。
# - go install / git clone / go mod download 网络类操作自动重试 3 次。

SINGBOX_VERSION="${SINGBOX_VERSION:-v1.13.14}"
GOMOBILE_VERSION="${GOMOBILE_VERSION:-v0.1.12}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK_DIR="${LIBBOX_WORK_DIR:-$ROOT_DIR/build/libbox-src}"
DEST_DIR="$ROOT_DIR/Frameworks"
LOG_FILE="$ROOT_DIR/build/libbox.log"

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

stage() {
  echo "== [$(date '+%H:%M:%S')] $* =="
  echo "::notice title=build-libbox stage::$*"
}

clone_singbox() {
  rm -rf "$WORK_DIR"
  git clone --depth 1 --branch "$SINGBOX_VERSION" \
    https://github.com/SagerNet/sing-box.git "$WORK_DIR"
}

main() {
  set -Eeuo pipefail
  set -x

  stage "检查环境"
  uname -a
  bash --version | head -n 1
  go version
  xcodebuild -version
  xcode-select -p || true
  xcrun --sdk iphoneos --find clang
  xcrun --sdk iphoneos --show-sdk-path
  go env GOPATH GOBIN GOMODCACHE GOPROXY GOTOOLCHAIN GOFLAGS

  stage "安装 gomobile $GOMOBILE_VERSION"
  export GOTOOLCHAIN=local
  export GOPROXY="${GOPROXY:-https://proxy.golang.org,direct}"
  export GOBIN="$(go env GOPATH)/bin"
  mkdir -p "$GOBIN"
  export PATH="$GOBIN:$PATH"
  retry go install "github.com/sagernet/gomobile/cmd/gomobile@$GOMOBILE_VERSION"
  retry go install "github.com/sagernet/gomobile/cmd/gobind@$GOMOBILE_VERSION"
  command -v gomobile
  command -v gobind
  # 注意：不要在这里跑 gomobile version——它要在 go.mod 模块上下文里
  # 才能确定版本，无模块目录下直接 exit 1（无害但干扰诊断）。

  # 注意：变量后紧跟全角字符必须加花括号。macOS bash 3.2 在 UTF-8
  # locale 下会把紧跟的多字节字符吞进变量名，set -u 时报
  # "SINGBOX_VERSION（: unbound variable" 直接退出
  # （2026-12-15 三轮 CI 均死于此行，annotation 定位）。
  stage "拉取 sing-box ${SINGBOX_VERSION}（官方仓库）"
  mkdir -p "$(dirname "$WORK_DIR")"
  retry clone_singbox
  cd "$WORK_DIR"
  gomobile version || true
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
}

mkdir -p "$ROOT_DIR/build"
: > "$LOG_FILE"

# main 在子 shell 中运行，输出 tee 到日志；退出码经 PIPESTATUS 取回。
# ::error:: 由父 shell 直接输出，不经过 tee，确保 GitHub 能解析为 annotation。
main 2>&1 | tee -a "$LOG_FILE"
rc="${PIPESTATUS[0]}"

if [ "$rc" -ne 0 ]; then
  echo "== build-libbox 失败，退出码 ${rc}，日志尾部 =="
  tail -n 40 "$LOG_FILE" || true
  # annotation 只带非 set -x 的尾部行，避免真实错误被跟踪噪音挤掉截断
  tail_text="$(grep -v '^+ ' "$LOG_FILE" | tail -n 6 | tr '\n' ' ' | cut -c1-900 | sed 's/%/%25/g; s/\r//g')"
  echo "::error title=build-libbox failed rc=$rc::$tail_text"
  exit "$rc"
fi

echo "::notice title=build-libbox::Libbox.xcframework 构建成功"
