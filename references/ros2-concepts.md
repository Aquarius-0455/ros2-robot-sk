# ROS2 核心概念与工程结构

## ROS2 是什么

机器人中间件：不是操作系统，而是跑在 Linux/Windows/macOS 上的通信与工具层。ROS 1 已于 2025 年 5 月停止维护，新项目一律用 ROS 2。

| 维度 | ROS 1 | ROS 2 |
|---|---|---|
| 通信中间件 | 自研 TCPROS | DDS |
| 实时性 | 无 | 有 |
| 平台 | 仅 Linux | Linux / Windows / macOS |
| 安全通信 | 无 | SROS2 |
| Python | Python 2 | Python 3 |
| 主节点 | 需要 rosmaster | 无，去中心化 |
| 生命周期管理 | 无 | Lifecycle Node |

## 五大通信机制

| 概念 | 类比 | 特点 | 典型场景 |
|---|---|---|---|
| **Node 节点** | 一个工位 | 最小执行单元，一个节点干一件事 | 读雷达、驱动电机 |
| **Topic 话题** | 广播电台 | 异步发布/订阅，一对多，持续数据流 | 传感器数据、图像、速度指令 |
| **Service 服务** | 一问一答 | 同步请求/响应，短操作 | 查询状态、触发拍照 |
| **Action 动作** | 带进度的任务 | 异步长任务，有反馈、可中途取消 | 导航到目标点 |
| **Parameter 参数** | 面板旋钮 | 节点运行时配置，可动态读写 | 限速、PID 增益 |

选择依据：持续流 → Topic；立即要结果 → Service；耗时且要看进度 → Action；调配置 → Parameter。

## 工作空间

```bash
mkdir -p ~/ros2_ws/src
cd ~/ros2_ws
colcon build            # 首次可为空，生成 build/install/log
source install/setup.bash   # 编译后必须 source，或写进 ~/.bashrc
```

目录约定：

```
ros2_ws/
├── src/     # 功能包源码
├── build/   # 编译中间文件（自动生成）
├── install/ # 安装产物（自动生成，运行时 source 这里）
└── log/     # 编译日志（自动生成）
```

## 功能包

```bash
cd ~/ros2_ws/src
ros2 pkg create my_pkg --build-type ament_python --dependencies rclpy std_msgs
ros2 pkg create my_cpp_pkg --build-type ament_cmake --dependencies rclcpp std_msgs
```

Python 包的结构要点：

- 节点脚本要注册到 `setup.py` 的 `console_scripts`，否则 `ros2 run` 找不到
- `launch/*.launch.py` 和 `config/*.yaml` 要在 `setup.py` 的 `data_files` 里用 `glob` 装进去
- `package.xml` 声明依赖，缺依赖时编译或运行会报错

## 环境加载（远程操作最容易踩的坑）

新终端必须先 source：

```bash
source /opt/ros/humble/setup.bash        # 按实际版本替换 humble/iron/jazzy
source ~/ros2_ws/install/setup.bash      # 每个工作空间
```

永久生效的常见做法是追加到 `~/.bashrc`。**但非交互 shell 不会执行它**：Ubuntu 的 `~/.bashrc` 开头有

```bash
case $- in
    *i*) ;;
      *) return;;
esac
```

非交互调用（ssh 执行命令、CI、脚本）会在这里提前 return，后面追加的 ROS source 根本不跑。这正是 `ros2-ssh.sh` 显式拼环境前缀的原因，见 SKILL.md。

## 坐标与常用消息类型速记

| 用途 | 消息类型 | 关键字段 |
|---|---|---|
| 速度指令 | `geometry_msgs/msg/Twist` | `linear.x/y/z`, `angular.x/y/z` |
| 里程计 | `nav_msgs/msg/Odometry` | `pose`, `twist`, `header.frame_id` |
| 激光雷达 | `sensor_msgs/msg/LaserScan` | `ranges`, `angle_min/max`, `range_min/max` |
| 点云 | `sensor_msgs/msg/PointCloud2` | `fields`, `width`, `height` |
| IMU | `sensor_msgs/msg/Imu` | `orientation`, `angular_velocity`, `linear_acceleration` |
| 电池 | `sensor_msgs/msg/BatteryState` | `percentage`, `voltage`, `temperature`, `power_supply_status` |
| 布尔状态 | `std_msgs/msg/Bool` | `data` |
| 空服务 | `std_srvs/srv/Empty` | — |

查询消息结构：`ros2 interface show <类型>`。

## 命名习惯（按需核实，不同项目会不同）

- 速度指令：`/cmd_vel`（有时带命名空间 `/robot1/cmd_vel`）
- 里程计：`/odom`
- 激光：`/scan`；3D 点云：`/points` 或 `/velodyne_points`
- 深度/RGB 相机：`/camera/depth/image_raw`、`/camera/color/image_raw`
- IMU：`/imu/data`
- 电池：`/battery_state`
- 关节状态：`/joint_states`

实际以 `ros2 topic list` 为准，不要臆测。
