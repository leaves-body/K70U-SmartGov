# K70U 智能省电流畅调度 v1.1.0

面向 **Redmi K70 至尊版 / K70 Ultra / Xiaomi 14T Pro**（代号 `rothko`，MT6989 天玑 9300+，HyperOS）的智能场景调度模块。
Magisk / KernelSU / APatch 通用，全参数可一键还原。

> 本模块为作者独立原创开发，专为 Redmi K70 至尊版深度定制，所有参数基于本机实测校准。
> **不保证其他机型兼容。刷入前请备份。**

---

## 1. 它做什么

一个模块解决四件事：**日常轻负载省电、分应用独立调度、游戏满血与旁路供电、一切可逆**。

| 档位 | 何时自动启用 | 主要动作 |
|---|---|---|
| **均衡** balanced | 日常亮屏使用 | top-app 唤醒加速（uclamp.min=32），后台组适度压制，其余保持原厂 |
| **省电** powersave | 息屏 / 夜间 / 低电量 / CPU 或电池过热 / 省电白名单应用 | 大核封顶（**只降不升**）、升频放缓（上去慢下来快）、GPU 限频 55%、后台收小核 |
| **性能** performance | 前台运行游戏或性能应用（含 120s 粘滞） | 解除全部封顶、uclamp 抬升、GPU 满血、可选联动旁路供电 |

档位由守护进程按优先级自动判定：
`锁定档 > 绝对温度兜底 > 游戏/性能应用 > CPU/电池温度保护 > 分应用(省电/均衡) > 充电 > 低电量 > 息屏/夜间 > 均衡`

## 2. v1.1.0 优化与新增功能

### 关键修复与底层优化
- **uclamp 写入顺序修复**：降低 `background` 上限前先将 `cpu.uclamp.min` 归零，避免因 `min > max` 触发内核 `EINVAL` 整条拒绝；抬升 `top-app` 前先确保 `max=max`。
- **夜间跨零点与八进制修复**：修复 `00:00`–`00:59` 及 `08:00`/`09:00` 在 `mksh` 下的前导零解析错误，支持任意跨零点时段（包括 `00:00` 结束）。
- **GPU 落锁优化与 GED 后端**：新增 MTK GED (`/sys/module/ged/parameters/gpu_cust_upbound_freq`) 后端支持，并跳过已锁定状态的冗余 `sleep 1` 阻塞。
- **单次遍历测温**：守护进程单次遍历 `thermal_zone` 同时获取 CPU 口径温度与全量最高温度，减少一半 sysfs I/O。
- **升级配置增量迁移**：覆盖安装新版本时保留已有配置，同时自动补全新增配置项。

### 新增功能
1. **分应用独立策略 (`app_profiles.cfg`)**：支持在 WebUI「应用」页为任意第三方应用单独指定 `性能` / `均衡` / `省电`，或一键将当前前台应用加入策略。
2. **充电电池温控保护 (`CHG_THERMAL_C`)**：充电时电池温度达到阈值（默认 42°C，带 2°C 回差防抖）自动切至省电档降温。
3. **游戏旁路供电 (`BYPASS_CHG`，默认关闭)**：边充边玩且处于性能/游戏模式、电量在安全区间（默认 20%–95%）时自动暂停电池充电以降低发热；退出游戏、息屏、低电量或停用/卸载模块时自动恢复充电。
4. **息屏轻量 Doze 维护 (`SCREEN_OFF_MAINT`，默认关闭)**：息屏未充电时按 2 小时冷却温和触发 `dumpsys deviceidle step`，减少待机唤醒。
5. **WebUI 实时遥测仪表盘**：通过 `ctl.sh telemetry` JSON 接口实时展示三簇 CPU 频率与上限、GPU 频率、CPU/电池温度、充放电功率 (W) 与实时温度趋势折线图，并修复了 v1.0.0 自动档高亮与游戏保持倒计时显示 bug。

## 3. 常用命令（su -c 执行）

```sh
sh /data/adb/modules/k70u_smartgov/bin/ctl.sh status     # 查看状态
sh /data/adb/modules/k70u_smartgov/bin/ctl.sh telemetry  # 输出 JSON 实时遥测
sh /data/adb/modules/k70u_smartgov/bin/ctl.sh doctor     # 只读自检（核对适配）
sh /data/adb/modules/k70u_smartgov/bin/ctl.sh cycle      # 循环切档（= Action 按钮）
sh /data/adb/modules/k70u_smartgov/bin/ctl.sh apps list  # 查看分应用策略
sh /data/adb/modules/k70u_smartgov/bin/ctl.sh bypass     # 查看/控制旁路供电
sh /data/adb/modules/k70u_smartgov/bin/ctl.sh restore    # 一键还原全部改动
sh /data/adb/modules/k70u_smartgov/bin/ctl.sh disable    # 停用并还原
```
