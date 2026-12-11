#!/usr/bin/env bash
#
# ros2-ssh.sh — 在 hosts.json 配置的 Linux/Ubuntu 主机上执行命令，自动加载 ROS2 环境。
#
# 用法:
#   ros2-ssh.sh [选项] <alias> <command...>
#   ros2-ssh.sh [选项] <alias> --file <脚本路径>
#
# 设计要点:
#   - 远端脚本经 stdin 喂给 `bash -s`，不拼进 ssh 命令行：Windows 命令行上限 32767 字符，
#     长脚本会被截断；走 stdin 同时也彻底避开了用户命令里的引号/管道/换行被吃掉的问题。
#   - ROS2 环境显式 source，不依赖 ~/.bashrc —— Ubuntu 的 ~/.bashrc 开头有
#     `case $- in *i*) ;; *) return;; esac`，非交互 shell 会提前 return，
#     追加在末尾的 `source /opt/ros/<distro>/setup.bash` 根本不执行。
#   - 不用 ControlMaster（Windows OpenSSH 多路复用支持不确定），每条命令一次独立连接。

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOSTS_FILE="${ROS2_HOSTS_PATH:-$HOME/.claude/ros2-robot/hosts.json}"
PATTERNS_FILE="$SCRIPT_DIR/safe-patterns.txt"
HOSTS_JS="$SCRIPT_DIR/hosts.js"

MAX_OUTPUT=262144      # 256 KB
DEFAULT_TIMEOUT=30
MAX_TIMEOUT=600

SAFE=0
LIST=0
TIMEOUT_SEC="$DEFAULT_TIMEOUT"
ALIAS=""
CMD=""
CMD_FILE=""

die() {
  printf '%s\n' "$*" >&2
  exit 1
}

usage() {
  cat <<'EOF'
ros2-ssh.sh — 在已配置的 Linux/Ubuntu 主机上执行命令（自动加载 ROS2 环境）

用法:
  ros2-ssh.sh [选项] <alias> <command...>
  ros2-ssh.sh [选项] <alias> --file <脚本路径>

选项:
  --safe              只读模式：命中危险模式直接拒绝，不连远端
  --timeout <秒>      本地超时，默认 30，最大 600
  --list              列出已配置主机
  -h, --help          显示本帮助

环境变量:
  ROS2_HOSTS_PATH     主机清单路径，默认 ~/.claude/ros2-robot/hosts.json

示例:
  ros2-ssh.sh --list
  ros2-ssh.sh --safe robot "ros2 node list"
  ros2-ssh.sh --safe robot --file scripts/probe.sh
  ros2-ssh.sh --timeout 120 robot "colcon build --symlink-install"
EOF
}

# ---- 参数解析 ----
while [ $# -gt 0 ]; do
  case "$1" in
    --safe)
      SAFE=1
      shift
      ;;
    --timeout)
      [ $# -ge 2 ] || die "--timeout 需要一个秒数参数"
      TIMEOUT_SEC="$2"
      shift 2
      ;;
    --timeout=*)
      TIMEOUT_SEC="${1#*=}"
      shift
      ;;
    --list)
      LIST=1
      shift
      ;;
    --file)
      [ $# -ge 2 ] || die "--file 需要一个脚本路径"
      CMD_FILE="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      die "未知选项: $1（用 --help 查看用法）"
      ;;
    *)
      if [ -z "$ALIAS" ]; then
        ALIAS="$1"
        shift
      else
        break
      fi
      ;;
  esac
done

# ---- 依赖检查 ----
command -v node >/dev/null 2>&1 || die "缺少 node，无法解析主机清单"
command -v ssh >/dev/null 2>&1 || die "缺少 ssh（Windows 应自带 OpenSSH）"
command -v timeout >/dev/null 2>&1 || die "缺少 timeout 命令（Git Bash 应自带 coreutils）"
[ -f "$HOSTS_JS" ] || die "找不到 $HOSTS_JS"

if [ "$LIST" = 1 ]; then
  node "$HOSTS_JS" list "$HOSTS_FILE"
  exit $?
fi

[ -n "$ALIAS" ] || { usage >&2; exit 1; }

if [ -n "$CMD_FILE" ]; then
  [ -f "$CMD_FILE" ] || die "脚本不存在: $CMD_FILE"
  CMD="$(cat "$CMD_FILE")"
else
  [ $# -gt 0 ] || { usage >&2; exit 1; }
  CMD="$*"
fi

if [ -z "${CMD//[[:space:]]/}" ]; then
  die "命令为空"
fi

# ---- 超时合法性 ----
case "$TIMEOUT_SEC" in
  ''|*[!0-9]*) die "--timeout 必须是正整数，收到: $TIMEOUT_SEC" ;;
esac
[ "$TIMEOUT_SEC" -ge 1 ] || die "--timeout 必须 >= 1"
if [ "$TIMEOUT_SEC" -gt "$MAX_TIMEOUT" ]; then
  TIMEOUT_SEC="$MAX_TIMEOUT"
  printf '提示: 超时上限为 %s 秒，已按上限处理\n' "$MAX_TIMEOUT" >&2
fi

# ---- 只读拦截 ----
# 返回 0 表示放行；返回 1 表示命中，stdout 输出命中的模式。
check_safe() {
  local cmd="$1"
  if [ ! -f "$PATTERNS_FILE" ]; then
    printf '警告: 找不到 %s，只读检查已跳过\n' "$PATTERNS_FILE" >&2
    return 0
  fi
  local pat
  while IFS= read -r pat || [ -n "$pat" ]; do
    case "$pat" in
      ''|'#'*) continue ;;
    esac
    if printf '%s' "$cmd" | grep -Eqi -- "$pat" 2>/dev/null; then
      printf '%s' "$pat"
      return 1
    fi
  done < "$PATTERNS_FILE"
  return 0
}

if [ "$SAFE" = 1 ]; then
  if HIT="$(check_safe "$CMD")"; then
    :
  else
    cat >&2 <<EOF
只读模式拒绝执行（--safe）

命令: $CMD
命中危险模式: $HIT

如确需执行，请先向用户说明完整命令与意图并获得确认，然后去掉 --safe 重跑。
EOF
    exit 2
  fi
fi

# ---- 解析主机 ----
if ! RESOLVED="$(node "$HOSTS_JS" resolve "$HOSTS_FILE" "$ALIAS" 2>&1)"; then
  printf '%s\n' "$RESOLVED" >&2
  exit 1
fi
eval "$RESOLVED"

[ -n "${H_HOST:-}" ] || die "别名 $ALIAS 解析后缺少 host"
[ -n "${H_USER:-}" ] || die "别名 $ALIAS 解析后缺少 user"

# keyPath 支持 ~ 前缀：ssh -i 不会展开 ~，这里在本地展开
case "${H_KEY_PATH:-}" in
  '~/'*) H_KEY_PATH="$HOME/${H_KEY_PATH#\~/}" ;;
esac

# ---- 拼远端脚本 ----
build_remote() {
  local cmd="$1"
  local varname i=0

  # 不设 set -e / set -u：ROS 的 setup.bash 在 set -u 下会因未定义变量报错
  printf 'set +u\nset +e\n'
  printf '\n# ---- ROS2 环境：显式 source，不依赖 rc 文件 ----\n'

  if [ -n "${H_ROS_DISTRO:-}" ]; then
    printf 'if [ -f /opt/ros/%s/setup.bash ]; then . /opt/ros/%s/setup.bash; fi\n' \
      "$H_ROS_DISTRO" "$H_ROS_DISTRO"
  else
    printf 'for d in /opt/ros/*/; do [ -f "$d/setup.bash" ] && . "$d/setup.bash" && break; done\n'
  fi

  if [ -n "${H_WORKSPACE_Q:-}" ]; then
    printf 'if [ -f %s/install/setup.bash ]; then . %s/install/setup.bash; fi\n' \
      "$H_WORKSPACE_Q" "$H_WORKSPACE_Q"
  fi

  if [ -n "${H_DOMAIN_ID:-}" ]; then
    printf 'export ROS_DOMAIN_ID=%s\n' "$H_DOMAIN_ID"
  fi

  while [ "$i" -lt "${H_SETUP_N:-0}" ]; do
    varname="H_SETUP_$i"
    printf '%s\n' "${!varname}"
    i=$((i + 1))
  done

  printf '\n# ---- 用户命令 ----\n'
  printf '%s\n' "$cmd"
}

REMOTE_SCRIPT="$(build_remote "$CMD")"

# ---- 执行 ----
SSH_OPTS=(
  -T
  -o BatchMode=yes
  -o ConnectTimeout=10
  -o LogLevel=ERROR
  -o StrictHostKeyChecking=accept-new
)
[ -n "${H_KEY_PATH:-}" ] && SSH_OPTS+=(-i "$H_KEY_PATH")
SSH_OPTS+=(-p "${H_PORT:-22}" "${H_USER}@${H_HOST}")

IN_FILE="$(mktemp)"
OUT_FILE="$(mktemp)"
trap 'rm -f "$IN_FILE" "$OUT_FILE"' EXIT

printf '%s' "$REMOTE_SCRIPT" > "$IN_FILE"

timeout "$TIMEOUT_SEC" ssh "${SSH_OPTS[@]}" "bash -s" \
  < "$IN_FILE" > "$OUT_FILE" 2>&1
RC=$?

# ---- 输出（带截断）----
BYTES="$(wc -c < "$OUT_FILE" | tr -d '[:space:]')"
if [ "${BYTES:-0}" -gt "$MAX_OUTPUT" ]; then
  head -c "$MAX_OUTPUT" "$OUT_FILE"
  printf '\n[truncated: %s bytes dropped]\n' "$((BYTES - MAX_OUTPUT))"
else
  cat "$OUT_FILE"
fi

# ---- 失败诊断 ----
if [ "$RC" -eq 124 ]; then
  printf '\n[timeout: 超过 %s 秒，连接已中断；以上是已捕获的输出]\n' "$TIMEOUT_SEC" >&2
elif grep -qiE 'no tty present|a terminal is required|sudo: a password is required' "$OUT_FILE" 2>/dev/null; then
  printf '\n提示: sudo 在非交互通道下无法输入密码。请在目标机为该用户配置 NOPASSWD sudoers，或改用交互终端登录。\n' >&2
elif grep -qiE 'permission denied \(publickey|host key verification failed' "$OUT_FILE" 2>/dev/null; then
  printf '\n提示: 认证失败。检查 hosts.json 里的 keyPath，以及目标机 ~/.ssh/authorized_keys 是否含对应公钥。\n' >&2
fi

exit "$RC"
