#!/usr/bin/env bash
set -euo pipefail

# LkzBox Linux 桌面端提权辅助脚本：
# 为 lkzbox-core 赋予 CAP_NET_RAW + CAP_NET_ADMIN，
# 从而在普通桌面用户下无需每次输入 sudo 密码即可运行 TUN 与 FlowTLS tcptls (FakeTCP)。
CORE_BIN="${1:-/usr/local/bin/lkzbox-core}"

if [[ ! -f "$CORE_BIN" ]]; then
  echo "错误：未找到 $CORE_BIN，请传入 lkzbox-core 实际路径"
  exit 1
fi

echo "[LkzBox] 为 $CORE_BIN 赋予 cap_net_raw,cap_net_admin+eip ..."
sudo setcap 'cap_net_raw,cap_net_admin+eip' "$CORE_BIN"
getcap "$CORE_BIN"
echo "[LkzBox] 完成！现在 LkzBox 桌面客户端可直接启动 TUN 与 FlowTLS tcptls 模式。"
