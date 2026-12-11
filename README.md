<div align="center">
  <img src="assets/logo.svg" width="132" alt="K70U SmartGov" />

  <h1>K70U SmartGov</h1>

  <p><b>Smart Governor for Redmi K70 Ultra</b><br />
可高度自适应的 Redmi K70 至尊版 · 智能场景调度模块</p>

  <p>
    <a href="https://leaves-body.github.io/K70U-SmartGov/">官网</a>
    ·
    <a href="https://github.com/leaves-body/K70U-SmartGov/releases">Releases</a>
    ·
    <a href="https://github.com/leaves-body/K70U-SmartGov/issues">反馈</a>
  </p>

  <p>
    <a href="https://github.com/leaves-body/K70U-SmartGov/releases/latest"><img alt="release" src="https://img.shields.io/github/v/release/leaves-body/K70U-SmartGov?label=release&color=2f3640&labelColor=555" /></a>
    <a href="https://github.com/leaves-body/K70U-SmartGov/stargazers"><img alt="stars" src="https://img.shields.io/github/stars/leaves-body/K70U-SmartGov?label=stars&color=2f3640&labelColor=555" /></a>
    <a href="https://github.com/leaves-body/K70U-SmartGov/issues"><img alt="issues" src="https://img.shields.io/github/issues/leaves-body/K70U-SmartGov?label=issues&color=2f3640&labelColor=555" /></a>
    <img alt="android" src="https://img.shields.io/badge/Android-14%2B-3ddc84?labelColor=555" />
    <img alt="root" src="https://img.shields.io/badge/Magisk%20KernelSU%20APatch-8b5cf6?labelColor=555" />
    <img alt="version" src="https://img.shields.io/badge/version-v2.1.6-3277f6?labelColor=555" />
  </p>
</div>

---

## 简介

**K70U SmartGov** 是面向 **Redmi K70 至尊版 / K70 Ultra / Xiaomi 14T Pro**（代号 `rothko`，MT6989 天玑 9300+，HyperOS）的智能场景调度模块。
Magisk / KernelSU / APatch 通用，全参数可一键还原。

刷入即用、无需任何设置——模块会**自动识别你在干什么**（日常 / 游戏 / 息屏 / 夜间 / 低电量 / 过热 / 充电），实时在「均衡 / 省电 / 性能」三档间切换，**日常省电、游戏满血、过热自动降温**，全参数可还原，开机失败自动回滚，临时 Root 也安心。

> 本模块为作者独立原创开发，专为 Redmi K70 至尊版深度定制，所有参数基于本机实测校准。
> **不保证其他机型兼容。刷入前请备份。**

## 为什么选它

| 特性 | 说明 |
|---|---|
| **开箱即用** | 默认 `auto` 档，刷入重启即生效，无需任何配置 |
| **智能场景调度** | 三档自动切换 + 分应用策略，识别游戏 / 日常 / 息屏 / 夜间 / 低电量 / 过热 / 充电 |
| **省电流畅兼得** | 日常轻负载压功耗、前台秒升频不卡顿，游戏满血输出，续航与流畅同时兼顾 |
| **深度温控** | CPU / 电池分口径测温避免误降频，过热自动降档；充电温控（46°C 协同阈值）保护电池 |
| **GPU 智能限频** | 省电档自动限频 55%、均衡档 85%、性能档满血，支持 MTK GED 后端 |
| **可视化 WebUI** | 实时遥测仪表盘（频率 / 温度 / 功率 / 趋势图），夜间时段、低电量阈值等全部可视化设置 |
| **安全可逆** | 全参数备份还原，开机失败 5 次自动回滚并保存现场快照，机型守卫防误刷，不动分区 |

## 它做什么

一个模块解决四件事：**日常轻负载省电、分应用独立调度、游戏满血、一切可逆**。

| 档位 | 何时自动启用 | 主要动作 |
|---|---|---|
| **均衡** balanced | 日常亮屏使用 | top-app 唤醒加速（uclamp.min=32），后台组适度压制，其余保持原厂 |
| **省电** powersave | 息屏 / 夜间 / 低电量 / CPU 或电池过热 / 省电白名单应用 | 大核封顶（**只降不升**）、升频放缓（上去慢下来快）、GPU 限频 55%、后台收小核 |
| **性能** performance | 前台运行游戏或性能应用（含 120s 粘滞） | 解除全部封顶、uclamp 抬升、GPU 满血、A720 地板保护 |

档位由守护进程按优先级自动判定：
`锁定档 > 绝对温度兜底 > 游戏/性能应用 > CPU/电池温度保护 > 分应用(省电/均衡) > 充电 > 低电量 > 息屏/夜间 > 均衡`

## 工作原理

1. **场景识别**：守护进程持续采样前台应用、CPU / 电池温度、电量、时段与充电状态，按优先级链判定当前档位；前台识别走 LSPosed 毫秒级通道，拿不到再走 dumpsys 兜底。
2. **参数下发**：CPU 百分比精确封顶、升频节奏、uclamp、GPU 频率、后台分组逐项下发；写入仅走白名单节点并校验路径，杜绝误写。
3. **与原厂温控协作**：坚持「只收紧、不放宽」——原厂温控压频时自动让位不覆盖；解除限制时只解本模块加的限制，永远不放宽原厂上限。
4. **全程可逆**：每个节点写入前备份（PPM 兼容三种节点格式），我方写入值单独记账；`restore` 只撤自己的改动，不碰原厂设置。

## WebUI 可视化

在模块管理器点「打开 WebUI」即可使用：

- **实时遥测**：CPU 各簇频率、温度、功率、GPU 状态与趋势图（参考频率动态换算）
- **可视化设置**：锁定档位、夜间时段、低电量阈值、分应用策略、充电时档位、充电电池过热降档、游戏稳帧参数、日志开关
- **场景日志**：档位自动切换记录，一键导出诊断日志

## 安全机制

- **开机守卫**：连续 5 次开机未完成自动停用回滚，触发时保存现场快照 `log/guard-snapshot.log`
- **机型守卫**：非 rothko 机型拒绝生效，误刷自动回滚
- **备份还原**：全部写入前备份，`ctl.sh restore` 一键还原；卸载自动清理并还原充电 / PPM 节点
- **写入白名单**：仅允许写入受支持的内核节点，拒绝异常路径

---

## 刷入方法

1. 下载 `K70U-SmartGov-v2.1.6.zip`（Releases 页）
2. 打开 Magisk / KernelSU / APatch → 模块 → 从本地安装，选择 ZIP
3. 重启完成，**无需任何设置**，模块自动开始工作
4. 在模块管理器点「打开 WebUI」即可查看实时状态与自定义设置

> 覆盖升级直接刷入新版本 ZIP 即可，已有配置自动保留并增量迁移。
> 停用/卸载会自动还原全部改动，不留残留。

---

## 更新日志

### v2.1.6（当前版本）—— 恢复闭环缺陷修复与 GPU 归属保护

- **修 `uninstall.sh` 兜底必然误报失败（P0）**：PPM 与 CPU 兜底恢复校验通过后立即删除对应 `mine.*` 标记，不再导致 `_restore_pending` 恒为 1 与快照永久残留，并去除重复告警日志。
- **修无 PPM 节点内核的 3 条误报（P0）**：`ppm_restore_max()` 改为先检查 `mine.ppm.*` 归属再检查节点存在性，K70U HyperOS 3 等无 `/proc/ppm` 节点内核执行还原时不再刷 3 条误报。
- **修 `restore_all()` 单簇失败阻塞全局 `mine` 清理（P0）**：每个 CPU 簇还原成功或让位时即时清理该簇 `mine.cpu_*`，同时纳管 `gpu.sh release` 返回状态。
- **统一 CPU/GPU 严格归属与原厂让位（P1）**：`tune.sh` 的 `cap_pct` / `release_cap` 改为与 PPM 一致的严格相等归属判断；`gpu.sh` 新增 `gpu.max` 归属记账与原厂温控让位，防止高温切档/还原顶穿原厂 GPU 限频。
- **WebUI 与配置细节修正（P2）**：修复 `GAME_STICKY_S=0` 回显为 `120` 的问题（默认 `60`）、修正中核簇名称为 `X4×3`、新增 `MTK_GAME_TUNE` 可视化开关，并将 `config.cfg` 等全部文件版本号统一为 `v2.1.6`（`versionCode=45`）。

### v2.1.5—— PPM 归属与恢复闭环加固

- **PPM 已有归属记录时严格比对（P0）**：不论当前值高于还是低于新目标，只要当前节点值不再等于本模块上次写入值，就主动让位，不覆盖运行期由系统或其他控制器修改的状态。
- **首次写入失败关闭（P0）**：当前 PPM 不可读或原始快照无法可靠保存时，不执行写入；先确保快照落盘，再修改节点。
- **PPM 恢复写后验证（P0）**：恢复原始值后回读确认；写入失败、快照缺失或回读不符时保留归属记录和快照，供后续重试。
- **恢复清理保护（P0）**：`restore_all` 不再无条件删除未完成恢复的 `mine.ppm_*` 记录；只有所有 PPM 归属记录都已处理后才清理快照。
- **卸载兜底加固（P1）**：缺少有效原始快照时不再猜测写入 `-1`；恢复后回读核对，不一致时保留恢复现场。
- **安装/升级保护（P0）**：移除安装时无条件清除 PPM 限制、拉高 CPU 上限和强制改写充电节点的操作；保留原厂动态限制与已有恢复记录。
- **CPU 恢复归属校验（P0）**：停用、卸载和 bootloop 兜底仅在当前 CPU 上限严格等于本模块记录时恢复原始快照；恢复后回读，不一致/不可读时保留恢复依据。
- **A720 地板与 MTK 节点策略沿用 v2.1.3**：保留 PPM 三态返回处理、MTK 写入/关闭回读验证及 WebUI 节点状态展示。
- **版本信息统一**：`v2.1.5`，`versionCode=44`。

### v2.1.2 —— PPM 归属重构与节点回读验证

- **PPM 归属制与原厂温控优先（P0）**：`ppm_set_max` 写入前实时校验当前 PPM 上限，原厂温控施加更低限制时严格让位；`ppm_restore_max` / `ppm_restore` 仅恢复存在本模块写入记录（`mine.ppm.*`）的簇，且若运行期被原厂温控压得更低则让位不覆盖，彻底避免误写 `-1` 解除非本模块限制。
- **卸载与异常恢复加固（P0）**：`uninstall.sh` 兜底分支改为严格按 `mine.ppm_*` 归属恢复，不再无条件向 3 簇写 `-1`，并补齐 GPU/SF/Joyose 清理与刷新率 `<=60` 防污染；`restore_all` 同步补齐 GPU 释放与 CPU 原厂让位保护。
- **A720 地板保护适配与可检测（P1）**：地板频率按 `scaling_available_frequencies` 向上吸附到真实频点，写入前检查 PPM 让位并做写后回读校验，结果落盘可观测。
- **MTK 节点写后回读验证（P1）**：`mtk_fpsgo`、`ged/dvfs_margin_value`、`migt/perf_mod` 统一经 `mtk_node_w` 回读确认，区分「生效 / 不支持 / 写入失败 / 回读不符」，同步展示在 `ctl.sh doctor` 与 WebUI「节点生效」诊断行。
- **配置校验加固（P1）**：修复 `ANIM_SCALE` 允许 `1..2` 等非法小数格式漏洞（限制 `0~10`），新增 `GAME_PKGS` 包名格式校验与 `CPUSET_SYSBG` 核号范围校验。
- **版本信息全文件统一（P2）**：`module.prop`（`versionCode=41`）、`customize.sh`、`ctl.sh`、`config.cfg`、`README.md` 与 WebUI 全部统一为 `v2.1.2`。

### v2.1.1 —— 省电与防误判修复

- **修 A720 地板永不触发**：旧版对比 `floor.*` 记账（首次为空导致地板失效），改对比 `cpu.*` 记账，仅我方压低时抬回地板，原厂温控压得更低则严格让位。
- **息屏省电**：分片唤醒 10s→20s，纯 sysfs 背光检测（零 dumpsys），亮屏瞬间即时响应重判定。
- **前台识别防误判**：LSP 残留包名但进程已杀时降级 dumpsys 核实；无候选进程直接跳过 dumpsys 预筛。
- **温度回差防震荡**：4°C 回差共享复用，手动锁性能档过热先降 `game_sustain`，不再直接跳省电档。
- **移除 TCP 缓冲压小窗**（5G/Wi-Fi 7 下压小窗口反而更耗电），旧改动自动还原。
- **新增 MT6989 FPSGO / GED / MIgT 联动**（`MTK_GAME_TUNE`，默认开）：游戏档开帧率抢占与 GED 余量 599，日常档关闭省电，全节点写前备份可还原。

### v2.1.0 —— CPU/PPM 温控协同与状态恢复重构

- **围栏只管理显示策略**：移除围栏对 `scaling_max_freq` 的反击写入和对 PPM 上限的无条件清除，避免覆盖 `game_sustain` 限频、对抗 PowerKeeper/内核温控。
- **PPM 按簇恢复原值**：新增 `ppm_restore_max()`，撤销本模块某个 cluster 的 PPM 修改时，优先恢复首次写入前备份的该簇原值（含 `-1`），不再一律清成无限制。
- **保留原厂温控最终控制权**：CPU/PPM 限频仍由调度策略执行，围栏不再主动顶穿系统限制。
- **版本元数据统一**：模块版本、安装说明与更新日志统一为 v2.1.0。


### v2.0.18 —— 修日常小卡+高功耗（粘滞/围栏收敛）

- **游戏粘滞 240s→60s 且非游戏前台 3 倍速衰减**：实测退游戏后粘滞把 performance 档顶满 4 分钟，日常应用期间电池 42-43°C、原厂温控把 CPU 上限压到 900/900/1600MHz，名义性能档实际比均衡档还慢且持续发热、功耗尖峰（瞬时电流 2.6A）。新版退游戏约 20 秒即回均衡档降温，切小窗/回消息再回游戏仍来得及。升级自动迁移旧默认 240→60，自设其他值不动。
- **围栏顶 CPU 只在游戏前台做**：粘滞期日常应用只保刷新率防御，不再维持性能上限发热耗电；回游戏立刻恢复全围栏，防暗切 60Hz 不受影响。
- **电池过热停顶 CPU**（`FENCE_BATT_MAX_C=42`）：实测电池 42°C 时原厂上限顶不回去，硬顶纯耗电；达到门槛后只保刷新率，CPU 交原厂温控。设 0 可关闭此门。
- **uclamp 写入回读验证**：实测 uclamp 全为 0 未生效且旧版无感知；新版整数/小数格式双试并回读，仍不生效写 guard 日志定位（内核拒绝或被其他模块改回）。同时补齐 `/dev/cpuctl_ksu`、`/dev/stune_ksu` 写入白名单（旧版 tune.sh 写这两个路径会被自家白名单拒绝）。

### v2.0.17—— 修「拨开关关模块不还原」残留

- **停用判定统一**：管理器拨开关关模块只生成模块目录的 `disable` 文件，旧版守护只认 `ctl.sh disable` 的标记，拨开关后频率上限无人还原、软重启后残留焊死（CPU/GPU 上限被压到一半以下）。新版守护识别 `disable`/`remove`/`disabled` 三种标记，亮屏最迟 5 秒、游戏/息屏分片内即全量还原（PPM、CPU/GPU 上限、uclamp、刷新率、SF 锁）再退出。
- **围栏/调参同步停手**：`ctl.sh` 围栏、应用档位与 `tune.sh` 入口改用同一停用判定，拨开关后不再有任何写入跟系统打架。
- **无 settings 备份也清 SF 锁**：旧版 `restore_settings` 无备份时提前返回，SF 模式锁标记可能残留；新版无条件清理。

### v2.0.16—— 修游戏周期性掉帧（围栏瘦身）

- **SF 模式锁只探测一次**：旧版围栏每 3 秒全量 `dumpsys SurfaceFlinger` 探测索引，抢合成器锁，拉状态栏/开小窗时必掉帧。新版锁定后整段跳过，稳态围栏零 dumpsys、零 settings 写入、零 PPM 节点写入。
- **不再强制 min_refresh_rate**：min=peak=120 锁死 LTPO 变刷，游戏+小窗/状态栏混合帧率内容必抖；新版只守 peak/user/miui，min 交还系统。
- **PPM 节点只在有记账时写**，不再每 3 秒无条件写 3 次触发策略重算。
- **游戏粘滞 120s→240s**：小窗/状态栏期间不掉档；稳帧限频放宽（CPU 90/95、GPU 95）减少重载场景掉帧。

### v2.0.15—— 根治游戏一直锁 60 帧

- **围栏与温度解耦**：旧版 CPU ≥78°C 围栏整停手并还原刷新率，打游戏常年 80°C+ 导致围栏从不运行、PowerKeeper/Joyose 暗切 60Hz 无人顶回。新版刷新率防御全程在线，CPU 顶频只受硬温控线（90°C）约束；game_sustain 稳帧档同样围栏。
- **备份防污染**：刷新率原值只备份 >60 的可信值，被压到 60 时记 null，退出游戏删除交还系统默认；旧污染备份（60）还原时直接删除，绝不写回锁死。
- **SurfaceFlinger 显示模式硬锁**（`GAME_SF_LOCK=1`）：settings 键强制不了实际显示模式，新增 SF 1035 模式锁（探测验证目标 Hz 索引后才锁，退出自动解锁）。
- **边充边玩不再拍进省电档**：游戏中电池过 46°C 改走 game_sustain 温和限频，≥55°C 才强制省电保护电池（`CHG_THERMAL_GAME_C=50`）。
- **游戏期围栏提速**：3 秒一轮补围栏（旧版 15 秒），Joyose 压回去立刻顶回。
- 刷入时自动清除残留的 60Hz 刷新率设置并迁移新配置项。

### v2.0.14—— 根治性能档 CPU/PPM 死锁低频与游戏锁 60 帧

- 修 `tune.sh` 解除封顶顺序颠倒：必须先解除 MTK PPM 硬锁（`ppm_clear_max`）再写 `scaling_max_freq`，彻底解决进游戏切性能档后 CPU 三簇被锁死在 1600/1500/600MHz 的死锁
- 修 `tune.sh` 让位误写 PPM：`cap_pct` 向原厂让位时不再把原厂瞬时低频焊死进 `/proc/ppm/policy/hard_userlimit_max_cpu_freq`
- 修 `release_cap` 恢复 `backup.tsv` 陈旧残血快照：确认解除我方限频后直接释放回 `cpuinfo_max_freq`
- 修 `performance` 档 `cpu.uclamp.max` 写 `500` 在 GKI 6.1 报错失效（改为 `max`），防止后台/系统服务残留省电档限流
- 修 `restore_all` / `uninstall.sh` 还原顺序（先解 PPM 再还原节点）与 `customize.sh` 升级即刻解救残留 CPU/PPM/GPU/60Hz 刷新率锁
- GPU 限频写后回读校验 + 返回码全链路传播，应用失败如实告警，不再误报成功
- 保留性能档围栏：温度安全区内顶回 PowerKeeper 压频、重申 120Hz，过热（≥78°C）自动停手交还原厂温控

### v2.0.13 —— 修游戏锁 60 帧 + 保存不生效

- 修性能档 GPU 被还原到 572MHz 半血导致游戏锁 60 帧：解除锁定改为写 OPP 满血频率，不再还原陈旧备份
- 写入白名单补 /dev/cpuctl：修复 uclamp 调度调优被误拒失效
- 清除旧版残留的刷新率强制设置，刷入时解锁 SurfaceFlinger、恢复 Joyose 后台权限
- 刷入页面提示语修正（按实际播报，去掉误导文案）
- 移除游戏刷新率强制接管（与 HyperOS 显示策略冲突反而锁 60 帧），交还系统管理；旧配置 `GAME_UNLOCK_120` 自动迁移关闭。
- 配置写入加锁 + 原子替换 + 写后校验；命令失败正确报错，WebUI / 管理器保存后回读核对。
- 补内核节点写入白名单：仅允许受支持节点前缀，拒绝路径穿越与异常路径。

### v2.0.12 —— 安全与恢复加固
- PPM 原始状态真正按备份还原（兼容三种节点格式，旧版只认纯数字格式）。
- CPU 封顶「只收紧、不放宽」：原厂温控压频时让位不覆盖，释放时只解本模块加的限制。
- GPU 遥测改用动态参考频率；guard 触发时保存现场快照，日志阈值统一为 5 次。

### v2.0.11 —— 原厂温控优先 + 游戏稳帧档
- 充电电池温控前置；游戏过热进入 `game_sustain` 温和稳帧档（参数可配），不骤降。
- 默认不抑制 Joyose；手动锁档不再绕过温度保护；热稳帧档解除 120Hz 锁交还 OEM。

### v2.0.10 —— 修复 guard 误停用
- 根因：v2.0.9 包丢失 `service.sh` 等启动脚本，boot_count 无人清零被误判开机失败。
- 补齐启动脚本 + 安装兜底清停用标记，刷完即恢复。

### v2.0.9 —— LSPosed 接入与游戏高刷
- 管理器兼作 Xposed 模块，毫秒级前台识别；新增游戏锁 120Hz。

### v2.0.8 —— 修复 11 处遗漏
- 充电还原漏网路径、解除封顶被污染备份锁死、PPM 索引/单位/格式三处纠错。

### v2.0.7 —— 流畅度回调
- 封顶回调到省电/流畅平衡点；uclamp.min 10→28 修打字卡顿；GPU 均衡档 75%→85%。

### v2.0.6 —— 均衡档功耗收紧
- 均衡档 CPU 封顶收紧（日常 5.2W → 3-4W），GPU 限频 75%。

### v2.0.5 —— 修复 PPM 残留
- 卸载/还原后 PPM 硬锁不再残留；A720 地板保护移到封顶后执行。

### v2.0.4 —— 修复充电断续
- 旁路关闭时不再误写充电节点；配置每轮热加载；恢复充电写入加固。

### v2.0.3 —— 充电模块协同
- 充电温控阈值 42→46°C，与「满血充电」类模块协同；配置自动迁移。

### v2.0.2 —— 修复亮屏切不回均衡
- 硬温控口径收窄为 CPU/SoC/GPU（全量传感器只留 100°C 兜底）；阈值上调 85°C + 回差。

### v2.0.1 —— 修复游戏帧率乱跳
- 硬温控加回差 + 游戏阈值放宽；切档日志带触发原因；一键导出诊断日志。

### v2.0 —— 融合 智能限频 精华
- 百分比精确封顶、PPM 第二道锁、A720 硬下限、只撤自己的帽、冲突检测。

### v1.1.x —— 早期修复合集
- v1.1.5 修 system-background uclamp 限频；v1.1.4 修息屏误判与均衡档参数；
- v1.1.3 修夜间高温冻结；v1.1.2 修游戏帧率乱跳；v1.1.1 修界面卡顿；v1.1.0 首个功能版。

---

## 常用命令（su -c 执行）

```sh
sh /data/adb/modules/k70u_smartgov/bin/ctl.sh status     # 查看状态
sh /data/adb/modules/k70u_smartgov/bin/ctl.sh telemetry  # 输出 JSON 实时遥测
sh /data/adb/modules/k70u_smartgov/bin/ctl.sh doctor     # 只读自检（核对适配）
sh /data/adb/modules/k70u_smartgov/bin/ctl.sh cycle      # 循环切档（= Action 按钮）
sh /data/adb/modules/k70u_smartgov/bin/ctl.sh apps list  # 查看分应用策略
sh /data/adb/modules/k70u_smartgov/bin/ctl.sh apps set <包名> <performance|balanced|powersave>  # 给应用设档
sh /data/adb/modules/k70u_smartgov/bin/ctl.sh restore    # 一键还原全部改动
sh /data/adb/modules/k70u_smartgov/bin/ctl.sh disable    # 停用并还原
```

---

## 注意事项

- **仅适配 Redmi K70 至尊版（rothko）**，其他机型请勿刷入（模块带机型守卫，误刷自动回滚）。
- 刷入前建议备份；虽支持一键还原与开机回滚，仍请自担风险。
- 与同类调度/温控模块**不要叠加使用**，避免参数互相覆盖；「满血充电」类模块可正常协同（充电温控阈值 46°C）。
- 默认配置即为日常最优，普通用户无需改动任何设置。

---

## 常见问题

- **刷入后需要设置吗？** 不需要。默认 `auto` 档全自动运行，想调参再打开 WebUI。
- **会更耗电吗？** 日常以均衡 / 省电档压功耗，前台游戏才放开满血，正常使用续航只增不减。
- **游戏过热会怎样？** 进入 `game_sustain` 温和稳帧档（参数可配），平滑降帧不骤降；配合充电温控保护电池。
- **出问题怎么办？** guard 开机守卫自动停用回滚（现场快照留在 `log/guard-snapshot.log`），也可 `ctl.sh restore` 一键还原，卸载不留残留。

---

**署名：酷安@神策ovo**
