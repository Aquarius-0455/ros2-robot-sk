# ROS2 命令速查

适用于 ROS 2 Humble / Iron / Jazzy（Ubuntu 22.04 / 24.04）。通用形式 `ros2 <命令> <子命令> [参数]`，任何命令加 `--help` 查细节。

## 节点

```bash
ros2 node list                  # 运行中的节点
ros2 node info /turtlesim       # 订阅者/发布者/服务详情
```

## 话题

```bash
ros2 topic list                 # 活跃话题
ros2 topic list -t              # 带消息类型
ros2 topic echo /imu/data       # 持续打印数据（不会退出）
ros2 topic echo --once /scan    # 只打一条
ros2 topic info /cmd_vel        # 发布/订阅者数量和类型
ros2 topic hz /camera/image_raw # 实际发布频率
ros2 topic bw /scan             # 带宽占用
ros2 topic pub --once /turtle1/cmd_vel geometry_msgs/msg/Twist \
  "{linear: {x: 2.0}, angular: {z: 1.0}}"      # 发布一条（危险：会动机器人）
ros2 topic pub --rate 1 /chatter std_msgs/msg/String "data: 'hello'"  # 持续发布
```

## 服务

```bash
ros2 service list               # 活跃服务
ros2 service list -t            # 带类型
ros2 service type /spawn        # 单个服务的类型
ros2 service find std_srvs/srv/Empty   # 按类型找服务
ros2 service call /clear std_srvs/srv/Empty              # 调用（危险）
ros2 service call /spawn turtlesim/srv/Spawn \
  "{x: 2.0, y: 2.0, theta: 0.0, name: 'turtle2'}"
```

## 动作（Action）

```bash
ros2 action list                # 活跃动作
ros2 action list -t             # 带类型
ros2 action info /<动作名>       # 详情
ros2 action send_goal --feedback /turtle1/rotate_absolute \
  turtlesim/action/RotateAbsolute "{theta: 1.57}"       # 危险：会动机器人
```

## 参数

```bash
ros2 param list                 # 所有节点的参数
ros2 param list /turtlesim      # 单个节点
ros2 param get /turtlesim background_r
ros2 param set /turtlesim background_r 150   # 危险：改变运行状态
ros2 param dump /turtlesim > p.yaml          # 导出（注意重定向会被 --safe 拦截）
ros2 param load /turtlesim p.yaml            # 加载（危险）
```

## 功能包

```bash
ros2 pkg list                   # 所有已安装包
ros2 pkg executables turtlesim  # 包内可执行文件
ros2 pkg prefix nav2_bringup    # 安装路径
ros2 pkg xml <包名>             # package.xml 内容
ros2 run turtlesim turtlesim_node    # 运行节点（危险：启动进程）
ros2 pkg create my_pkg --build-type ament_python --dependencies rclpy std_msgs
ros2 pkg create my_cpp_pkg --build-type ament_cmake --dependencies rclcpp std_msgs
```

## 接口

```bash
ros2 interface list                        # 所有 msg/srv/action
ros2 interface show geometry_msgs/msg/Twist
ros2 interface show sensor_msgs/msg/LaserScan
ros2 interface show nav2_msgs/action/NavigateToPose
ros2 interface package turtlesim           # 包内接口
ros2 interface packages                    # 包含接口的包
```

## rosbag

```bash
ros2 bag info robot_data/       # 话题、时长、消息数
ros2 bag record -a -o robot_data            # 录制全部（危险）
ros2 bag record /scan /odom -o robot_data   # 录制指定话题（危险）
ros2 bag play robot_data/ --rate 0.5 --clock  # 回放（危险）
ros2 bag play robot_data/ --loop              # 循环回放
```

## launch

```bash
ros2 launch nav2_bringup navigation_launch.py          # 启动（危险）
ros2 launch my_robot robot.launch.py use_sim_time:=true
ros2 launch my_robot robot.launch.py --show-args       # 查可用参数
```

## 环境与守护进程

```bash
export ROS_DOMAIN_ID=42         # 局域网隔离，同一机器人集群必须一致
export ROS_LOCALHOST_ONLY=1     # 仅本机通信
ros2 daemon status / start / stop
ros2 doctor                     # 系统健康检查
ros2 doctor --report            # 完整报告
```

## 构建 colcon

```bash
colcon build                                        # 全部编译
colcon build --packages-select my_robot             # 只编一个包
colcon build --packages-up-to my_robot              # 连依赖一起编
colcon build --symlink-install                      # 日常开发推荐
colcon build --cmake-args -DCMAKE_BUILD_TYPE=Release
colcon test / colcon test --packages-select my_robot
colcon test-result --verbose
colcon graph                                        # 依赖图
```

编译后必须 `source install/setup.bash` 才能被运行时找到（ros2-ssh.sh 已按 hosts.json 的 workspace 自动处理）。

## 可视化与调试工具

```bash
rqt            # 主界面
rqt_graph      # 节点/话题拓扑图（最常用）
rqt_plot       # 实时曲线
rqt_console    # 日志
rqt_reconfigure# 动态调参
rviz2          # 3D 可视化
rviz2 -d my.rviz
rviz2 --ros-args -p use_sim_time:=true   # 配合 bag/Gazebo
gz sim         # Gazebo（新版）
ros2 run ros_gz_bridge parameter_bridge /cmd_vel@geometry_msgs/msg/Twist@gz.msgs.Twist
```

rviz2 常用 Display：RobotModel（URDF）、LaserScan、PointCloud2、Image、Map、Path、TF、Marker。

## 排障与技巧

```bash
ros2 topic list | grep camera   # 模糊过滤
ros2 node info /my_node         # 完整信息
ros2 topic pub --help           # 忘了用法就查 help
sudo apt install python3-argcomplete   # 开启 ros2 命令 Tab 补全
```

多机通信：同一局域网 + 同一 `ROS_DOMAIN_ID` 即可互相发现。

参数文件示例（params.yaml）：

```yaml
my_node:
  ros__parameters:
    speed: 1.5
    max_distance: 10.0
    frame_id: "base_link"
```

```bash
ros2 run my_pkg my_node --ros-args --params-file params.yaml
ros2 run my_pkg my_node --ros-args -p use_sim_time:=true
```
