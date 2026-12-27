#!/usr/bin/env bash
set -euo pipefail

# LkzBox 统一核心构建脚本：
# 从同级 ../FlowTLS 仓库构建带 with_flowtls + with_quic(含 hysteria Hy1) 的全平台内核。
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CORE_DIR="$ROOT_DIR/core-go"
FLOWTLS_VER="$(cat "$ROOT_DIR/../FlowTLS/VERSION" 2>/dev/null || echo "1.14.4-rev.53")"
TAGS="with_flowtls,with_quic,with_gvisor,with_utls,with_clash_api,with_dhcp"
LDFLAGS="-s -w -X github.com/luowei729/lkzbox-core/libbox.CoreBuildVersion=${FLOWTLS_VER}"

TARGET="${1:-linux-amd64}"
OUT_DIR="$CORE_DIR/bin"
mkdir -p "$OUT_DIR"

cd "$CORE_DIR"

case "$TARGET" in
  linux-amd64|linux-arm64|darwin-arm64|darwin-amd64|windows-amd64|windows-arm64)
    GOOS="${TARGET%-*}"
    GOARCH="${TARGET#*-}"
    EXT=""
    [[ "$GOOS" == "windows" ]] && EXT=".exe"
    echo "[build-core] 构建 lkzbox-core (${GOOS}/${GOARCH}) version=${FLOWTLS_VER}"
    CGO_ENABLED=0 GOOS="$GOOS" GOARCH="$GOARCH" \
      go build -trimpath -tags "$TAGS" -ldflags "$LDFLAGS" \
      -o "$OUT_DIR/lkzbox-core-${GOOS}-${GOARCH}${EXT}" ./cmd/lkzbox-core
    ;;
  android-aar)
    echo "[build-core] 构建 Android/TV libbox.aar (gomobile bind) version=${FLOWTLS_VER}"
    if ! command -v gomobile >/dev/null 2>&1; then
      echo "错误：未找到 gomobile，请先执行 go install github.com/sagernet/gomobile/cmd/gomobile@latest && gomobile init"
      exit 1
    fi
    mkdir -p "$ROOT_DIR/android/app/libs"
    gomobile bind -v -androidapi 24 -target android \
      -javapkg com.lkzbox.core \
      -tags "$TAGS" -ldflags "$LDFLAGS" \
      -o "$ROOT_DIR/android/app/libs/libbox.aar" ./libbox
    ;;
  ohos-arm64)
    echo "[build-core] 构建 HarmonyOS 7 liblkzbox.so (arm64)"
    CGO_ENABLED=1 GOOS=linux GOARCH=arm64 \
      go build -buildmode=c-shared -trimpath -tags "$TAGS" -ldflags "$LDFLAGS" \
      -o "$OUT_DIR/liblkzbox-ohos-arm64.so" ./capi
    ;;
  *)
    echo "不支持的目标: $TARGET"
    echo "用法: $0 <linux-amd64|linux-arm64|darwin-arm64|darwin-amd64|windows-amd64|windows-arm64|android-aar|ohos-arm64>"
    exit 2
    ;;
esac
