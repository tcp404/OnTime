# OnTime 架构规范

## 设计目标

- 菜单栏常驻、低干扰；所有倒计时状态只有一个事实源。
- 绝对截止时间驱动，时钟只负责刷新显示；非 running 状态不推进。
- 退出/重启不丢任务；通知与菜单栏颜色是同一状态的不同表现。
- 只在登录项和通知权限上依赖系统能力，不联网、不做云同步。

## 目录职责

| 路径 | 职责 |
| --- | --- |
| `Sources/OnTime` | AppKit 应用入口与生命周期、菜单栏、快捷面板、设置窗口、登录项界面 |
| `Sources/OnTimeCore` | 倒计时状态机、时间计算、任务持久化、每日重复、通知调度 |
| `Tests/OnTimeCoreTests` | 核心行为与持久化/通知注入测试 |
| `scripts/` | 构建、图标、签名、公证 |
| `docs/` | 维护者文档与交互设计稿 |

## 依赖方向

- `OnTime` → `OnTimeCore`；`OnTimeCore` 只依赖 Foundation、Combine、UserNotifications，不依赖 AppKit/SwiftUI，也不反向引用界面。
- `OnTimeCore` 是唯一状态源；UI 通过 `@ObservedObject` / Combine 订阅 `@Published` 状态，不维护第二份计时器或任务副本。
- 应用入口在 `OnTimeApp.swift`，通过 `NSApplicationDelegate` 管理窗口；菜单栏使用 `MenuBarController`，设置窗口由 `SettingsWindowController` 管理。

## 倒计时状态

- `CountdownState` 包含 idle、running、paused、finished；当前界面主要产生 idle、running、finished，paused 仅保留在模型与恢复路径中。
- `targetDate` 是绝对截止时间；`timeRemaining` 是对其的派生值（`TimeRemaining.from`）。
- `start()` 只会基于当前目标计算一次剩余时间并启动每秒刷新；运行中的每次刷新只更新显示与通知判断。
- `prepareForTermination()` 只保存当前任务并停止运行时资源，不清除任务；`stop()` 才会取消恢复并停止。
- `dailySchedule` 存在时表示每日重复；下一目标以本地日历计算，考虑夏令时与 23/25 小时日。
- 非 running 状态（idle/paused/finished）读取冻结的 `timeRemaining`，不会在重启后自行推进；运行中任务按绝对截止时间恢复。

## 持久化

- 只有一个任务：`countdown.currentTask.v1`（JSON，`SavedCountdownTask` v1）。
- 保存字段含版本、UUID、绝对截止时间、状态、冻结剩余时间、保存时间，以及可选的完成通知与每日重复字段。
- 在 start、改目标、stop、完成等状态变化时保存；启动时校验数据（时间有限、running 必须有 id 等），无效数据不会自动启动也不会覆盖旧数据。
- 通知相关偏好保存在 UserDefaults（`reminders.*`）；窗口位置按窗口保存；这些键的兼容性同样需要保持。
- 不保存通知权限本身——权限以系统授权状态为准。

## 通知与视觉

- 提醒频率由 `NotificationFrequency` 决定：smart 规则为 >1h 每小时、10min<剩余≤1h 每 5 分钟、最后 10 分钟只做视觉预警；也可固定每分钟/5 分钟/15 分钟/每小时。
- 到点通知有 pending 状态，授权状态以 `UNAuthorizationStatus` 为准；未授权时会话不重放错过的提醒。
- 菜单栏颜色只由 `CountdownUrgency.level` 决定：运行中 60<剩余≤600 橙色，0<剩余≤60 红色；其他状态恢复正常。
- 通知声音、进度提醒和到点通知可独立开关。

## 启动流程

1. 注册当前 bundle 与图标信息（`LSRegisterURL`），初始化 `OnTimeCore`（恢复任务、读取偏好、请求通知权限）。
2. 创建菜单栏控制器；按需创建设置窗口，二者共享同一个 core。
3. 登录时启动通过 `SMAppService.mainApp` 管理；系统状态是唯一真实来源，不在启动时自动注册。
4. 退出时保存任务，但不取消正在进行的倒计时。

## 测试

- `Tests/OnTimeCoreTests` 覆盖时间取整/格式化、紧急度阈值、提醒频率、每日下一次时间、绝对截止时间恢复、退出保存、`stop` 取消恢复、损坏数据、通知注入。
- 测试通过 `OnTimeCore(defaults:notificationCenter:now:calendar:)` 注入隔离依赖；`testingNotificationRequest` 捕获通知请求而不发真实通知。
- 系统通知、菜单栏图标和登录项授权属于手动验证范围，改动时在 PR 中说明验证过的版本和系统。

## 架构回归检查

- 不要把 SwiftUI/AppKit 引入 `OnTimeCore`。
- 不要在 UI 或定时器里另存一份倒计时状态。
- 不要把绝对截止时间改成按已运行时长累加。
- 修改持久化字段必须兼容 v1 数据并补充恢复测试。
- 修改提醒规则、每日重复或菜单栏阈值时，同步更新测试和本文件。
