#!/bin/bash
# 安装 KeepOn 的免密规则。必须以 root 运行（由 App 通过「以管理员身份运行」调用）。
# 只放行这一条命令：pmset -a disablesleep 0 或 1。别的命令照旧要密码。
set -euo pipefail

uid="${1:-$(id -u)}"
user="$(id -nu "$uid" 2>/dev/null || true)"
if [ -z "$user" ]; then
    echo "找不到 uid=$uid 对应的用户" >&2
    exit 1
fi

if [ "$(id -u)" -ne 0 ]; then
    echo "需要 root 权限" >&2
    exit 1
fi

dest="/private/etc/sudoers.d/keepon-$uid"
dir="$(dirname "$dest")"

if [ ! -d "$dir" ]; then
    echo "$dir 不存在" >&2
    exit 1
fi

owner="$(stat -f '%Su:%Sg' "$dir" 2>/dev/null || echo unknown)"
if [ "$owner" != "root:wheel" ]; then
    echo "警告：$dir 属主是 $owner，按 sudo 的安全要求应为 root:wheel，已停止。" >&2
    exit 1
fi

umask 077
tmp="$(mktemp "$dir/.keepon-sudoers.XXXXXX")"
cat > "$tmp" <<EOF
$user ALL=(root) NOPASSWD: NOSETENV: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1
EOF

if ! visudo -c -f "$tmp" >/dev/null 2>&1; then
    rm -f "$tmp"
    echo "生成的规则未通过 visudo 语法检查，已回滚。" >&2
    exit 1
fi

chown root:wheel "$tmp"
chmod 0440 "$tmp"
mv -f "$tmp" "$dest"

if ! visudo -c >/dev/null 2>&1; then
    rm -f "$dest"
    echo "整体 sudoers 检查失败，已删除刚写入的规则。" >&2
    exit 1
fi

echo "已写入 $dest"
