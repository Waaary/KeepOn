#!/bin/bash
# 删除 KeepOn 的免密规则。以 root 运行。
set -euo pipefail

uid="${1:-$(id -u)}"
dest="/private/etc/sudoers.d/keepon-$uid"

if [ "$(id -u)" -ne 0 ]; then
    echo "需要 root 权限" >&2
    exit 1
fi

if [ -f "$dest" ]; then
    rm -f "$dest"
    echo "已删除 $dest"
else
    echo "$dest 不存在，无需删除"
fi

if ! visudo -c >/dev/null 2>&1; then
    echo "警告：sudoers 整体检查未通过，请手动执行 sudo visudo 排查。" >&2
    exit 1
fi
