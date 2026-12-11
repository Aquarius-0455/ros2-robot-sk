# ros2-robot

一个 Claude Code Skill：让 AI 直接通过 SSH 操作远端 Linux/Ubuntu 机器人的 ROS2 环境——查节点、读话题、排 TF、跑 colcon、看日志。只读操作默认放行，会让机器人动起来的操作必须先问你。

## 特性

- **ROS2 环境自动加载**：不依赖 `~/.bashrc`，显式 source `/opt/ros/<distro>/setup.bash` 和工作空间的 `install/setup.bash`——解决非交互 shell 下 `ros2: command not found` 的经典问题
- **安全默认**：`--safe` 模式按 `scripts/safe-patterns.txt` 拦截 `sudo`/`rm`/`topic pub`/`launch` 等命令，命中即拒绝、不连远端
- **优雅降级**：目标机没装 ROS2 也能用，`probe.sh` 会明确报告并按普通 Linux 运维工作，不会擅自装包
- **流式命令保护**：默认 30 秒本地超时（可到 600 秒），输出 256 KB 截断，`topic echo`/`bag play` 不会挂死
- **零外部依赖**：只需要本机 OpenSSH + bash + Node（解析 JSON 配置），不装任何 npm 包
- **长驻节点方案**：`setsid nohup` + 日志轮询，替代超时硬等
- **ROS2 知识库**：`references/` 内含命令速查、核心概念、机器人 12 模块、Launch/TF2/ros2_control/Nav2、排错表

## 安装

```bash
# 复制到 Claude Code 的用户级 skills 目录
cp -r ros2-robot ~/.claude/skills/
# 或者用符号链接（推荐，方便更新）
ln -s "$PWD/ros2-robot" ~/.claude/skills/ros2-robot
```

要求：bash（Windows 用 Git Bash）、OpenSSH、Node（任意现代版本）、coreutils 的 `timeout`。macOS 默认没有 `timeout`，需 `brew install coreutils` 并使用 `gtimeout`（或建别名）。

## 配置

创建主机清单 `~/.claude/ros2-robot/hosts.json`（可用环境变量 `ROS2_HOSTS_PATH` 覆盖路径）：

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

| 字段 | 说明 |
|---|---|
| `alias` | 本机使用的别名，命令里用它指代机器 |
| `keyPath` | 私钥路径，支持 `~/`；**不存密码**，首次用 `ssh-copy-id <user>@<host>` 授权公钥 |
| `rosDistro` | 可选。不填则自动取 `/opt/ros/*` 下第一个版本 |
| `workspace` | 可选。支持 `ros2_ws` / `~/ros2_ws` / 绝对路径，自动 source `install/setup.bash` |
| `domainId` | 可选。会导出为远端 `ROS_DOMAIN_ID`，多机联调必备 |
| `setupCommands` | 可选。任意环境准备命令，如 `export TURTLEBOT3_MODEL=waffle` |

## 使用

```bash
S=~/.claude/skills/ros2-robot/scripts

$S/ros2-ssh.sh --list                                # 列出主机
$S/ros2-ssh.sh --safe robot --file $S/probe.sh       # 环境探测（OS/ROS2/工作空间/资源）
$S/ros2-ssh.sh --safe robot "ros2 node list"         # 只读查询
$S/ros2-ssh.sh --safe robot "ros2 topic hz /scan"    # 话题频率
$S/ros2-ssh.sh --safe --timeout 3 robot "ros2 topic echo /scan"
$S/ros2-ssh.sh --timeout 120 robot "colcon build --symlink-install"
```

在 Claude Code 里直接说人话即可触发 Skill："连一下机器人看看有哪些节点"、"雷达话题现在多少 Hz"、"导航不动了帮我查一下 TF"。

## 安全模型

**只读默认，危险操作先问。** 分两层：

1. 技术层：`--safe` 按 `scripts/safe-patterns.txt`（单一真源）匹配，命中即拒绝且不连远端
2. 规则层：SKILL.md 要求 Claude 默认带 `--safe`；确需危险命令时，必须先向用户说明完整命令与意图、等确认后再去掉 `--safe` 执行

被拦截的典型命令：

- 提权/系统：`sudo`、`reboot`、`systemctl stop/restart`
- 删除/覆盖：`rm`、`mv`、`dd`、`mkfs`、`>` 重定向、`sed -i`
- **物理世界风险**：`ros2 topic pub`（发速度指令）、`ros2 service call`、`ros2 action send_goal`、`ros2 launch`、`ros2 run`、`ros2 param set`
- 包管理：`apt install`、`pip install`

模式表是黑名单，防误操作而非蓄意绕过——个人工具场景下的合理取舍。

## 目录结构

```
ros2-robot/
├── SKILL.md                 # Skill 定义：触发词、工作流、安全边界、常见坑
├── references/
│   ├── ros2-commands.md     # 命令速查（node/topic/service/action/param/pkg/interface/bag/launch + colcon）
│   ├── ros2-concepts.md     # 五大概念、工作空间、环境加载
│   ├── robot-architecture.md# 服务机器人 12 模块 + 典型话题名
│   ├── ros2-advanced.md     # Launch / TF2 / ros2_control / Nav2
│   └── troubleshooting.md   # 排错表
├── scripts/
│   ├── ros2-ssh.sh          # 核心封装：环境前缀 → ssh → 超时 → 截断
│   ├── probe.sh             # 远端探测脚本
│   ├── hosts.js             # 主机清单解析
│   └── safe-patterns.txt    # 危险命令模式（单一真源）
└── config/hosts.example.json
```

## 设计笔记

几个非显然的实现决定，详细踩坑过程见博客：

- 远端脚本经 **stdin** 喂给 `bash -s`，不拼进 ssh 命令行：绕开 Windows 32767 字符上限，且命令里的引号/管道/换行原样穿透
- ROS2 环境**显式 source**：Ubuntu 的 `~/.bashrc` 开头有非交互保护 `case $- in *i*) ;; *) return;; esac`，追加的 source 在非交互下根本不执行
- `--safe` 扫描的是**整个文件文本**：给 `--file` 用的脚本里避免出现 `sudo`、`apt install`、裸 `>` 字样
- 不用 ControlMaster：Windows OpenSSH 多路复用支持不确定，每条命令一次独立连接（约 1 秒开销）

## 验证状态

- 本地逻辑全部验证：拦截/放行、超时（exit 124）、截断（256 KB）、引号穿透、别名解析
- 用"假 ssh"（`PATH` 劫持）离线验证了远端脚本拼装，无需真机
- 真机 ROS2 环境验证待做（需要一台装了 ROS2 的机器）

## License

[MIT](LICENSE)
