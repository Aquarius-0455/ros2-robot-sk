# probe.sh — 在远端主机上执行的探测脚本。
#
# 用法（从本机）:
#   ros2-ssh.sh --safe ALIAS --file ~/.claude/skills/ros2-robot/scripts/probe.sh
#
# 这个文件是「远端脚本」，不是本机脚本：它会被 ros2-ssh.sh 经 stdin 喂给远端的
# `bash -s`，所以里面的 $HOME / $(...) 都在远端求值。ROS2 环境已由 ros2-ssh.sh
# 的环境前缀加载好，这里的 command -v ros2 反映的是真实可用状态。

echo "===== 主机 ====="
hostname 2>/dev/null || echo "(hostname 不可用)"
uname -a

echo
echo "===== 系统 ====="
if [ -f /etc/os-release ]; then
  grep -E '^(PRETTY_NAME|VERSION_ID)=' /etc/os-release 2>/dev/null
else
  echo "(没有 /etc/os-release，可能不是 systemd 系发行版)"
fi
echo "当前用户: $(id -un 2>/dev/null || echo '?')  (uid=$(id -u 2>/dev/null || echo '?'))"
# 提权检查不在这里做：它属于「先问再执行」的操作，只读探测不该触发。
# 需要时单独向用户确认后执行。

echo
echo "===== ROS2 ====="
if [ -d /opt/ros ]; then
  echo "已安装发行版: $(ls /opt/ros 2>/dev/null | tr '\n' ' ')"
else
  echo "未发现 /opt/ros —— 这台机器没有安装 ROS2"
fi
echo "ROS_DISTRO   = ${ROS_DISTRO:-(未设置)}"
echo "ROS_DOMAIN_ID= ${ROS_DOMAIN_ID:-(未设置)}"
echo "ros2 可执行  = $(command -v ros2 2>/dev/null || echo '(不在 PATH)')"
echo "colcon       = $(command -v colcon 2>/dev/null || echo '(不在 PATH)')"

echo
echo "===== 工作空间 ====="
found_ws=0
for d in "$HOME"/*_ws "$HOME"/*/ros2_ws /opt/*_ws; do
  if [ -d "$d" ]; then
    found_ws=1
    if [ -d "$d/install" ]; then
      echo "$d  (已编译: 有 install/)"
    else
      echo "$d  (未编译: 无 install/)"
    fi
  fi
done
[ "$found_ws" = 0 ] && echo "(未发现常见工作空间目录)"

echo
echo "===== 资源 ====="
df -h / 2>/dev/null | tail -1
free -h 2>/dev/null | head -2 || echo "(free 不可用)"

echo
echo "===== ROS 相关服务 ====="
if command -v systemctl &>/dev/null; then
  systemctl list-units --type=service --state=running --no-pager 2>/dev/null \
    | grep -i ros || echo "(没有正在运行的 ROS 相关 systemd 服务)"
else
  echo "(systemctl 不可用)"
fi

echo
echo "===== 工具链 ====="
for c in ros2 colcon rviz2 rqt gz gazebo python3 base64 docker git; do
  printf '%-10s %s\n' "$c" "$(command -v "$c" 2>/dev/null || echo '-')"
done

echo
echo "===== 结论 ====="
if command -v ros2 &>/dev/null; then
  echo "ROS2 可用（$ROS_DISTRO）。可以直接跑 ros2 命令。"
else
  echo "ROS2 不可用。这台机器可以当普通 Linux 用，但跑不了 ros2 命令。"
  echo "如需安装，参考 https://docs.ros.org/en/humble/Installation.html"
  echo "（不要擅自装包 —— 先向用户确认版本与安装位置。）"
fi
