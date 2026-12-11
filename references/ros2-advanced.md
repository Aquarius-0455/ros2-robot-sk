# ROS2 进阶：Launch / TF2 / ros2_control / Nav2

从"单个节点"到"能自主导航的整车"的四个关键层。

## 1. Launch 文件

推荐 Python `.launch.py`（比 XML 强：可条件判断、可事件编排、可动态改名/传参/重映射）。

多节点启动（`robot_bringup.launch.py`）：

```python
from launch import LaunchDescription
from launch_ros.actions import Node

def generate_launch_description():
    return LaunchDescription([
        Node(package='learning_pkg', executable='speed_publisher',
             name='publisher', output='screen',
             parameters=[{'publish_rate': 20.0, 'use_sim_time': False}],
             remappings=[('/cmd_vel', '/robot1/cmd_vel')]),
        Node(package='learning_pkg', executable='speed_subscriber',
             name='subscriber', output='screen'),
    ])
```

带参数声明 + 外部 YAML（`advanced_bringup.launch.py` 要点）：

```python
from ament_index_python.packages import get_package_share_directory
from launch.actions import DeclareLaunchArgument
from launch.substitutions import LaunchConfiguration

DeclareLaunchArgument('use_sim_time', default_value='false'),
DeclareLaunchArgument('params_file', default_value=...),
Node(..., parameters=[LaunchConfiguration('params_file')],
     arguments=['--ros-args', '-p', ['use_sim_time:=', LaunchConfiguration('use_sim_time')]])
```

Python 包的 `setup.py` 必须把 launch 和 config 装进去：

```python
from glob import glob
data_files=[
    ('share/ament_index/resource_index/packages', ['resource/' + package_name]),
    ('share/' + package_name, ['package.xml']),
    ('share/' + package_name + '/launch', glob('launch/*.launch.py')),
    ('share/' + package_name + '/config', glob('config/*.yaml')),
],
```

运行：

```bash
colcon build --packages-select learning_pkg
source install/setup.bash
ros2 launch learning_pkg robot_bringup.launch.py
ros2 launch learning_pkg robot_bringup.launch.py --show-args   # 查可用参数
```

## 2. TF2 坐标变换

TF 是一棵有向无环树，典型链：`map -> odom -> base_link -> laser_frame`。回答的问题：雷达看到的障碍物在房间里的哪个位置。

常用命令：

```bash
# 发布静态 TF（无需写代码）: x y z yaw pitch roll parent child
ros2 run tf2_ros static_transform_publisher 0.2 0 0.15 0 0 0 base_link laser_frame

# 查两个坐标系之间的实时相对位姿
ros2 run tf2_ros tf2_echo base_link laser_frame

# 生成当前系统 TF 树 PDF（frames.pdf）
ros2 run tf2_tools view_frames
```

代码侧要点（Python）：

- 静态广播：`StaticTransformBroadcaster` + 一个 `TransformStamped`
- 监听：`Buffer` + `TransformListener`；`buffer.transform(point, 'target')` 需要 `tf2_geometry_msgs`
- 捕获三类异常：Lookup（没这条链）、Connectivity（树断开）、Extrapolation（时间超范围）

## 3. ros2_control

直接写 Python 驱动电机的问题：换硬件要重写驱动；Python GC 和调度抖动撑不住 1 kHz 闭环。`ros2_control` 把硬件差异藏在标准接口后（Hardware Interface / Controller Manager / Controller）。

`controllers.yaml` 要点：

```yaml
controller_manager:
  ros__parameters:
    update_rate: 100          # Hz
    joint_state_broadcaster:
      type: joint_state_broadcaster/JointStateBroadcaster
    diff_drive_base_controller:
      type: diff_drive_controller/DiffDriveController

diff_drive_base_controller:
  ros__parameters:
    left_wheel_names: [left_wheel_joint]
    right_wheel_names: [right_wheel_joint]
    wheel_separation: 0.30
    wheel_radius: 0.05
    publish_rate: 50.0
    odom_frame_id: odom
    base_frame_id: base_link
    enable_odom_tf: true       # 自动发 odom -> base_link
    linear.x.max_velocity: 1.0
    angular.z.max_velocity: 2.0
```

配好后控制器自动收 `/cmd_vel`、发 `/odom` 和 `odom -> base_link` TF。

## 4. Nav2 自主导航

架构上就是五大概念的融合 + 代价地图 + 行为树。下发给 Nav2 的典型接口是 Action：

```
navigate_to_pose  [nav2_msgs/action/NavigateToPose]
```

Python 客户端要点（`nav_to_goal_client.py`）：

```python
from nav2_simple_commander import BasicNavigator  # 简单场景可用
# 或者直接用 ActionClient：
#   ActionClient(node, NavigateToPose, 'navigate_to_pose')
#   wait_for_server -> send_goal_async(goal, feedback_callback)
#   目标: header.frame_id='map', pose.position + orientation(四元数)
#   feedback 里有 distance_remaining / navigation_time
#   结果 status == 4 表示成功
```

从 yaw 转四元数：

```python
import math
q = (0.0, 0.0, math.sin(yaw / 2), math.cos(yaw / 2))  # x y z w
```

## 5. 集成演示流程

```bash
# 安装
sudo apt update
sudo apt install -y ros-$ROS_DISTRO-navigation2 ros-$ROS_DISTRO-nav2-bringup ros-$ROS_DISTRO-turtlebot3*

# 仿真世界
export TURTLEBOT3_MODEL=waffle
export GAZEBO_MODEL_PATH=$GAZEBO_MODEL_PATH:/opt/ros/$ROS_DISTRO/share/turtlebot3_gazebo/models
ros2 launch turtlebot3_gazebo turtlebot3_world.launch.py

# Nav2 + RViz
export TURTLEBOT3_MODEL=waffle
ros2 launch turtlebot3_navigation2 navigation2.launch.py use_sim_time:=True

# 下发目标
ros2 run learning_pkg nav_to_goal_client
```

在 RViz 里先点 "2D Pose Estimate" 给初始位姿，再下发目标。

## 6. 排错速查

| 症状 | 原因 | 处理 |
|---|---|---|
| `Timed out waiting for transform from base_link to map` | TF 树断、没定位、缺静态 TF | `view_frames` 检查 `map->odom->base_link` 链 |
| 机器人收到目标不走 | 没设初始位姿；代价地图 inflation 挡住 | RViz 设 "2D Pose Estimate"；调小 `inflation_radius` |
| launch 找不到 executable | 没注册 `console_scripts` 或没编译 | 查 `setup.py`、重编、重 source |
| 动态参数改了不生效 | 节点没注册参数回调 | `add_on_set_parameters_callback` |

完整排错表见 `troubleshooting.md`。
