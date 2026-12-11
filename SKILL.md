---
name: ros2-robot
description: Use when users ask to connect to a Linux/Ubuntu robot over SSH, run ROS2 commands remotely, debug ROS2 nodes/topics/TF/Nav2, or mention 机器人、ROS2、乌班图、Ubuntu、SSH、远程、小乌龟、turtlesim、话题、节点、服务、action、导航、建图、雷达、底盘、launch、colcon、rviz、ros2_control、Nav2、TF2、DDS、ROS_DOMAIN_ID、取数据、看日志、机器人不动了.
keywords:
  - 机器人
  - ROS2
  - ros2
  - 乌班图
  - Ubuntu
  - SSH
  - 远程
  - 小乌龟
  - turtlesim
  - 话题
  - topic
  - 节点
  - node
  - 导航
  - nav2
  - 建图
  - slam
  - 雷达
  - 底盘
  - launch
  - colcon
  - rviz
  - TF
metadata:
  version: 0.1.0
---

# ROS2 机器人远程操作

通过 SSH 在 Linux/Ubuntu 机器人上执行命令，自动加载 ROS2 环境。

## 前置条件

所有远端操作都走这一个入口：

```bash
~/.claude/skills/ros2-robot/scripts/ros2-ssh.sh [--safe] [--timeout 秒] <alias> <command...>
```

主机清单在 `~/.claude/ros2-robot/hosts.json`（可用环境变量 `ROS2_HOSTS_PATH` 覆盖）：

```json
{
  "hosts": [
    {
      "alias": "robot",
      "host": "192.168.1.100",
      "port": 22,
      "user": "ubuntu",
      "keyPath": "C:/Users/you/.ssh/id_ed25519",
      "rosDistro": "humble",
      "workspace": "ros2_ws",
      "domainId": 42,
      "setupCommands": []
    }
  ]
}
```

- `rosDistro` 不填则自动取 `/opt/ros/*` 下第一个版本
- `workspace` 支持 `ros2_ws` / `~/ros2_ws` / 绝对路径，编译后自动 source `install/setup.bash`
- `domainId` 不填则用远端默认；多机联调时必须与其它机器一致
- `setupCommands` 可放任意环境准备命令（如 `export TURTLEBOT3_MODEL=waffle`）
- **不存密码**：只用密钥认证。用户要加新机器时，让他提供 host/user/密钥路径，帮他写入清单
- **清单初始为空**：首次使用必须先向用户要连接信息并写入 `hosts.json`，否则所有命令都会报"未找到主机别名"
- **首次连通**：若报 `Permission denied (publickey)`，让用户自己执行一次 `ssh-copy-id <user>@<host>`（需要交互输密码，Claude 代劳不了），之后本机密钥即可免密登录

查看已配置主机：

```bash
~/.claude/skills/ros2-robot/scripts/ros2-ssh.sh --list
```

## 工作流

1. **不确定环境时先探测**：

   ```bash
   S=~/.claude/skills/ros2-robot/scripts
   $S/ros2-ssh.sh --safe <alias> --file $S/probe.sh
   ```

   探测结果会告诉你：有没有 ROS2、版本、工作空间、ROS_DOMAIN_ID、资源情况。
   **没有 ROS2 的机器**：明确告知用户"这台机器没装 ROS2"，给出官方安装链接，
   然后按普通 Linux 运维处理（ls/cat/ps/df 等照常可用）。不要擅自 apt install。

2. **只读查询默认带 `--safe`**：node/topic/service/action/param 查询、echo、hz、
   bag info、colcon build、日志查看等。

3. **会改变机器人状态的操作**（下表）**必须先向用户说明完整命令和意图，
   得到明确确认后**，再去掉 `--safe` 执行。

## 安全边界（单一真源：scripts/safe-patterns.txt）

**可直接执行（--safe 放行）：**

- `ros2 node|topic|service|action|param|pkg|interface` 的 list/info/echo/hz/bw/type/find
- `ros2 bag info`、`ros2 doctor`
- `colcon build` / `colcon test`
- `ls cat grep find tail head df free ps uptime uname systemctl status journalctl ss ip addr env`

**必须先确认（--safe 会拒绝）：**

- 提权与系统：`sudo` `su`，`systemctl start/stop/restart`，`reboot` `shutdown`
- 删除与覆盖：`rm` `mv` `dd` `mkfs`，重定向 `>` `>>`，`sed -i`
- 进程：`kill` `pkill` `killall`
- 权限：`chmod` `chown` `passwd`
- 包管理：`apt install/remove` `pip install` `npm install`
- **会让机器人动起来**：`ros2 topic pub`（发速度指令！）、`ros2 service call`、
  `ros2 action send_goal`、`ros2 launch`、`ros2 run`
- 改状态：`ros2 param set/load`、`ros2 bag record/play`、`ros2 daemon stop/restart`
- 管道进 shell：`| sh` `| bash`，`curl ... | sh`

## 长驻节点怎么起

`ros2 launch` / `ros2 run` 不会自己退出。**不要**用 `--timeout` 硬等：

```bash
$S/ros2-ssh.sh <alias> "mkdir -p ~/ros2-logs && setsid nohup bash -c '<命令>' > ~/ros2-logs/<名字>.log 2>&1 & echo started"
$S/ros2-ssh.sh --safe <alias> "tail -50 ~/ros2-logs/<名字>.log"
```

起之前先确认没有同名进程已经在跑：`ros2-ssh.sh --safe <alias> "pgrep -af <关键字>"`。

## 参考文档（按需读取）

| 文件 | 内容 |
|---|---|
| `references/ros2-commands.md` | 命令速查：node/topic/service/action/param/pkg/interface/bag/launch + colcon |
| `references/ros2-concepts.md` | 五大概念、工作空间与包结构、环境加载 |
| `references/robot-architecture.md` | 服务机器人 12 模块、各模块典型话题名与消息类型 |
| `references/ros2-advanced.md` | Launch / TF2 / ros2_control / Nav2 配置要点 |
| `references/troubleshooting.md` | 排错表：环境没 source、DDS 发现不到、TF 断链、Nav2 不动 |

## 常见坑

1. **`ros2: command not found`** —— 脚本已显式 source `/opt/ros/*/setup.bash`，
   不依赖 `~/.bashrc`。若仍找不到，说明机器没装 ROS2，先跑 probe 确认。
2. **`ros2 node list` 看不到其它机器/容器里的节点** —— 检查两边 `ROS_DOMAIN_ID`
   是否一致、`ROS_LOCALHOST_ONLY` 是否被设成 1、防火墙是否放行 DDS 组播。
3. **`ros2 topic echo` 挂住是正常的** —— 它在持续输出。查一次就够时用
   `--once`，或依赖脚本默认 30 秒超时。
4. **第一次连一台新机器会写 known_hosts** —— 脚本用 `accept-new`；如果主机重装过
   导致密钥变更是会直接失败的，需要用户手动 `ssh-keygen -R <host>` 后重连。
5. **sudo 在远程非交互下会失败**（no tty / 需要密码）—— 提示用户配置 NOPASSWD
   sudoers，或者让用户自己开终端交互执行。
6. **中文/引号/管道穿透** —— 命令整体经 stdin 传给远端 `bash -s`，本地 shell 和
   ssh 都不会吃掉引号。所以**整条命令作为一个参数传入**，不要自己在外面加转义层。
7. **输出被截断** —— 上限 256 KB，超出会有 `[truncated: N bytes dropped]` 标记。
   要看全量就缩小命令范围或用 grep 过滤。
8. **`--safe --file` 检查的是整个文件文本** —— 脚本注释里出现 `sudo`、`rm `、
   裸 `>`（如 `<alias>` 这种尖括号文本会命中重定向规则）也会被拒。自写远端脚本时
   避免这些字样，或者对确实安全的脚本去掉 `--safe`（需先向用户说明）。
9. **超时后的退出码是 124** —— 部分输出仍会返回。别把它当成命令执行失败，
   而是"跑太久被截断"。
