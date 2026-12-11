# 服务机器人 12 大模块

把人形类比套到机器人上：算力平台是大脑、运动控制器是脊髓/小脑、BMS/PDB 是心脏和血管、传感器是感官。ROS2 是中间件：传感器发话题，算力平台订阅处理，再通过服务/动作下发指令。

## 1. 底盘

| 驱动方式 | 能力 | 适用 |
|---|---|---|
| 差速（两驱动轮） | 前进后退 + 原地转 | 走廊、教育科研 |
| 全向（麦克纳姆轮） | 可横移 | 窄通道、实验场地；地面要平 |
| 舵轮 | 全向 + 重载 | 商用 AMR；最贵最复杂 |

防护等级：IP44 防溅水；IP54 防尘+喷水（仓储/医院）；IP65+ 工业密封。

ROS2 角色：`ros2_control` 收 `/cmd_vel`（`geometry_msgs/Twist`），由编码器反馈发 `/odom`（`nav_msgs/Odometry`），与 Nav2 闭环。

## 2. 算力平台

跑感知、决策、规划：传感器读取、SLAM、路径规划、AI 推理。单板不够用的原因：高层任务容忍约 100 ms 延迟，底层控制要 1 ms 级——所以"大脑 + 小脑"分立。

| 方案 | 定位 |
|---|---|
| NVIDIA Jetson | CUDA、Isaac ROS，感知/具身首选 |
| RK3588 | 低功耗、带 NPU、BOM 低 |
| x86 工控机 | 单线程最强、驱动兼容最好 |
| 树莓派 5 | 最便宜、社区最好，仅原型 |

典型节点：`slam_toolbox`/`cartographer`、`nav2`、`robot_localization`、AI 推理节点。

## 3. 运动控制平台

MCU + RTOS，读编码器、跑 PID（500 Hz–1 kHz）、输出 PWM。必须独立于 Linux：Linux 非实时，调度抖动会让电机不稳。

总线：EtherCAT（微秒级，菊花链）、CAN（毫秒级，总线）、micro-ROS over 串口/USB（点对点，教学）、UART/RS485（单轴简单场景）。

通过 `ros2_control` 收 `/cmd_vel`，发 `/odom` 和 `/joint_states`。

## 4. BMS 电池管理

防过充、过放、热失控。功能：SOC 估算、SOH 评估、电芯均衡、热管理、CAN 故障码。

ROS2 驱动转成 `/battery_state`（`sensor_msgs/msg/BatteryState`）：
`percentage`（如 0.82）、`voltage`、`temperature`、`power_supply_status`。
地值一般低于 0.20 触发返航充电任务。

## 5. PDB 电源分配板

电池 24 V/48 V 转 12 V/19 V（算力）、5 V/12 V（传感器）、24 V/48 V（电机驱动）。直接接电池会烧低压器件，电机开关噪声会干扰传感器和 MCU。设计要点：隔离多路输出、每路保险、LC/EMC 滤波、可选 UART/CAN 上报电流。

## 6. 自动充电

充电桩 + 车上对接模块，无人值守 7×24 必备。导引：红外（±5 mm）或视觉 ArUco/AprilTag（±2 mm）。实现为 Nav2 行为树节点：低电量事件 → 规划到桩路径 → 最后 30 cm 精对位 → 恢复调度。

## 7. 安全与急停

唯一不能做成 ROS2 节点的模块：独立硬件回路，OS 崩了也有效。

1. 蘑菇头急停串在电机电源回路，断开继电器
2. 安全激光雷达（自带安全处理器/PLC，警告区+保护区，毫秒制动），工业场地需 PLd/SIL2 认证
3. 防撞条微动开关做被动保护

状态话题：

```
/emergency_stop  [std_msgs/msg/Bool]    # 急停是否触发
/safety_zone     [std_msgs/msg/String]  # "normal" / "warning" / "stop"
```

## 8. 传感器

| 传感器 | 说明 | 话题 / 类型 |
|---|---|---|
| 2D 激光雷达 | 单线单平面；看不到桌腿/台阶沿 | `/scan` LaserScan |
| 3D 激光雷达（16 线+） | 点云 | `/points` PointCloud2 |
| 固态激光雷达 | 无旋转件、体积小、寿命长 | 视驱动 |
| RGBD 深度相机 | 入门 0.3–3 m；RealSense D4xx 级 0.2–10 m；ZED X 级 0.2–20 m 带 IMU | `/depth/image`、`/color/image_raw`、`/imu/data` |
| RGB 相机 | 视频回传、人脸、扫码；工业球机 RTSP+PTZ | 视驱动 |
| IMU | 加速度+陀螺；消费级漂移几分钟，工业级几十分钟 | `/imu/data` Imu |

RGBD 能补激光盲区：玻璃、镜子、黑色物体。

## 9. 无线通信

| 制式 | 带宽/时延 | 角色 |
|---|---|---|
| WiFi 6 | >500 Mbps, <10 ms | 室内主链路 |
| 4G LTE | ~100 Mbps, ~50 ms | 备份 + OTA |
| 5G | >1 Gbps, <5 ms | 密集实时回传 |
| LoRa/Mesh | kbps | 电梯、低功耗设备 |

推荐 WiFi + 4G 双链路：WiFi 掉线是机器人失联的主要原因。承载 DDS 发现、`rosbridge_server` 远程监控、云端调度（WebSocket/MQTT）。

## 10. 交互平台

触摸屏（10–15 寸）、本地 ASR/TTS、LLM API、Web 控制台、手机 App。典型话题：

```
/voice_command  [std_msgs/msg/String]            → 任务调度节点
/task_status    [std_msgs/msg/String]            → 交互节点订阅
/battery_state  [sensor_msgs/msg/BatteryState]   → 显示电量
```

## 11. 扩展板

解决接口/协议/电平不匹配：x86 的 CAN/EtherCAT 卡、GPIO 板、多串口板、Mini-PCIe 4G/5G、风扇控制板。

## 12. 电梯控制

车上网关 + 电梯柜 IoT 网关，实现呼梯、到站检测、开门检测、入梯时序。最难部署：各品牌（奥的斯、三菱、通力、日立）协议私有且随型号/年代变化，必须现场勘察。

Nav2 行为树插件接口：

```
/elevator/call    [std_msgs/msg/Int32]   # 呼叫楼层
/elevator/status  [std_msgs/msg/String]  # "arriving" / "door_open" / "door_close"
/elevator/floor   [std_msgs/msg/Int32]   # 当前楼层
```

## 五类场景的典型配置

| 场景 | 要点 |
|---|---|
| 教育科研 | 差速底盘 + 树莓派 5 + STM32/micro-ROS + 2D 雷达 + D435i，数千元级 |
| 室内配送 | 舵轮底盘 IP44+、RK3588、CAN 底盘、48 V/20 Ah BMS、三层安全、16 线雷达、WiFi6+4G、梯控 |
| 巡检安防 | IP54、Jetson Orin NX/RK3588、RTSP 球机、WiFi6+5G，算力投向"看懂视频" |
| 仓储 AMR | 重载 IP54+、x86、EtherCAT 伺服、PLd/SIL2 安全雷达 + 3D 导航雷达、WMS 对接；认证周期要前置 |
| 具身/人形 | AGX Orin 跑 VLA/SLAM/Nav2/MoveIt2；FPGA/DSP/RT MCU 控 20+ 关节 1 kHz；EtherCAT；固态雷达；ZED X 级相机；麦克风阵列 + LLM |

## 在远程排障时的用法

用户说"机器人在某模块出问题"时，按上表找到对应话题快速验证：

- 底盘不动 → `ros2 topic echo /cmd_vel`、`/odom` 是否有数据
- 电池异常 → `ros2 topic echo /battery_state`
- 急停触发 → `ros2 topic echo /emergency_stop`
- 雷达异常 → `ros2 topic hz /scan`、`ros2 topic echo /scan --once`
- 电梯卡住 → `/elevator/status`

先确认话题存在，再看频率，再看内容。
