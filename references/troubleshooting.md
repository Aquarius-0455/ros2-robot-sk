# ROS2 远程排错速查

按症状查表。每条都给了"先跑什么命令确认"。

## 环境类

| 症状 | 可能原因 | 确认命令 | 处理 |
|---|---|---|---|
| `ros2: command not found` | 没装 ROS2，或环境没 source | `ls /opt/ros`、`command -v ros2` | 没装 → 告知用户并给官方安装链接；装了 → ros2-ssh.sh 会自动 source，检查 hosts.json 的 `rosDistro` 是否拼错 |
| `source: /opt/ros/xxx/setup.bash: No such file` | 版本写错 | `ls /opt/ros` | 改 hosts.json 的 `rosDistro`，或留空自动探测 |
| 工作空间包找不到（`Package 'xxx' not found`） | 编译后没 source，或没编译 | `ls ~/ros2_ws/install/setup.bash` | hosts.json 配 `workspace`；确认 `colcon build` 成功过 |
| 非交互下 `ros2` 找不到但交互终端正常 | `~/.bashrc` 的交互保护提前 return | 对比 `bash -ic 'command -v ros2'` 与 `bash -c 'command -v ros2'` | 这是已知坑；ros2-ssh.sh 已显式 source，不要依赖 rc 文件 |

## 通信类（DDS）

| 症状 | 可能原因 | 确认命令 | 处理 |
|---|---|---|---|
| `ros2 node list` 为空但节点明明在跑 | 不同的 `ROS_DOMAIN_ID`；或节点在另一台机器/容器 | 两端 `echo $ROS_DOMAIN_ID` | 统一 domain id（hosts.json 的 `domainId` 会导出到远端） |
| 本机能看节点，远程 SSH 后看不到 | DDS 走组播，绑定接口不对；`ROS_LOCALHOST_ONLY=1` | `env \| grep ROS_` | 去掉 `ROS_LOCALHOST_ONLY`；多网卡时设 `ROS_AUTOMATIC_DISCOVERY_RANGE` 或 DDS 配置限定网卡 |
| 跨机器发现不到 | 防火墙拦组播（UDP 7400+） | `sudo ufw status`（需确认后执行） | 放行同网段；或改用单播发现配置 |
| 话题能列出但 echo 没数据 | 发布者没在发、QoS 不匹配 | `ros2 topic info /xxx`、`ros2 topic hz /xxx` | 看 pub 数量；QoS 不匹配时 echo 加 `--qos-reliability best_effort` 等 |
| 容器里外互相看不见 | 容器网络隔离 | `ip addr` 对比网段 | host 网络模式，或配 DDS 单播发现 |

## 传感器与话题类

| 症状 | 确认命令 | 处理 |
|---|---|---|
| 雷达没数据 | `ros2 topic hz /scan` | 0 Hz → 驱动节点没跑/USB 掉线 → `ls /dev/ttyUSB*`、`dmesg \| tail -50`（dmesg 可能需要 sudo） |
| 相机有话题但图像黑 | `ros2 topic echo /camera/color/image_raw --once` | 看帧内容；黑屏多为曝光/驱动/带宽问题 |
| 频率异常低 | `ros2 topic hz /xxx` | 算力过载或带宽不够 → `top`、`df -h`、`free -h` |
| IMU 漂移 | `ros2 topic echo /imu/data` | 消费级静置几分钟就漂；检查校准文件是否加载 |

## TF 与导航类

| 症状 | 确认命令 | 处理 |
|---|---|---|
| `Timed out waiting for transform from base_link to map` | `ros2 run tf2_tools view_frames` | 检查 `map->odom->base_link` 链是否完整；补静态 TF 或检查定位节点 |
| `Warning: Invalid frame ID "xxx"` | `ros2 topic echo /tf --once` | 收发端 frame_id 命名不一致 |
| 下发导航目标不动 | `ros2 action list`、`ros2 topic hz /cmd_vel` | 有 `/cmd_vel` 无输出 → Nav2 没规划；无 `/cmd_vel` → action 没进 Nav2 |
| 到目标附近转圈 | — | 差速底盘原地对准 yaw；看 `rotate_to_goal` 参数 |
| 代价地图把路"堵死" | RViz 看 costmap | 调小 `inflation_radius`；检查障碍物标记是否残留 |
| RViz 没设初始位姿 | — | 点 "2D Pose Estimate" |

## 进程与系统类

| 症状 | 确认命令 | 处理 |
|---|---|---|
| launch 报 executable 找不到 | `ros2 pkg executables <包名>` | 包装了没编译/没 source；Python 包查 `setup.py` 的 `console_scripts` |
| 节点崩溃循环重启 | `journalctl -u <服务> -n 100` 或 launch 日志 | 看堆栈；常见是参数文件路径错、依赖缺 |
| 磁盘满了导致编译失败 | `df -h` | 清理旧 `build/ install/ log/`（**先确认再删**） |
| 内存不够被 OOM kill | `free -h`、`dmesg \| grep -i oom` | 减并发、加 swap、查泄漏 |
| 时间不同步导致 bag/TF 异常 | `date`、`timedatectl` | 校时（chrony/systemd-timesyncd） |

## 远程操作自身的问题

| 症状 | 处理 |
|---|---|
| `Permission denied (publickey)` | 检查 hosts.json 的 `keyPath`；目标机 `~/.ssh/authorized_keys` 是否含本机公钥；`ssh -v` 调试 |
| `Host key verification failed` / 主机密钥变更 | 机器重装过。用户确认后执行 `ssh-keygen -R <host>` 再连 |
| `sudo: a password is required` | 非交互 ssh 无法输密码。让用户配 NOPASSWD sudoers，或自己开终端执行 |
| 命令输出被截断 | 有 `[truncated: N bytes]` 标记；缩小命令范围或 grep 过滤 |
| 命令超时 | 默认 30 s。`--timeout` 最大 600。长任务改用长驻节点模式（见 SKILL.md） |
| 中文乱码 | 远端 locale 问题。`locale` 检查；必要时 `export LANG=C.UTF-8` 前缀 |
