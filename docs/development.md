# OnTime 开发规范

## 基本约定

- 使用 Xcode 26+（含 macOS 26 SDK）构建；应用最低运行 macOS 13。应用是原生菜单栏 AppKit 应用，界面使用 SwiftUI。
- 本地操作统一通过 `justfile`；构建、图标、签名与版本注入规则集中在 `scripts/`，不要在 CI 或文档里另写一套。
- 面向维护者的文档使用简体中文；`README.md` 面向用户。

## 代码组织

- `Sources/OnTimeCore`：倒计时状态、时间计算、任务持久化、每日重复、通知调度。
- `Sources/OnTime`：应用入口与生命周期、菜单栏、快捷面板、设置窗口、登录项界面。
- `Tests/OnTimeCoreTests`：核心行为测试。
- `scripts/`：`build-app.sh`、`notarize-app.sh`、`Info.plist`、`MakeIcon.swift`、`OnTime.entitlements`。
- `docs/`：构建、开发、架构文档与交互设计稿。

## 行为与架构约定

- 状态只由 `OnTimeCore` 维护；UI 不维护第二份计时器或任务状态。
- 倒计时以绝对截止时间为准；非 running 状态保持冻结，恢复运行按截止时间重新计算。
- v1 持久化格式和已有偏好键保持兼容；损坏或无效数据不得自动启动或被覆盖。
- 每日重复、智能提醒频率和菜单栏颜色阈值属于产品行为，修改时同步测试与 `docs/architecture.md`。
- 登录时启动由 `SMAppService.mainApp` 管理；系统状态是唯一真实来源，只有安装版可以新增登录项，不在启动时自动注册。
- 界面改动先对齐 `docs/design/design-wireframe.html`，保持菜单栏快捷面板与独立设置窗口的分工。
- 新增跨模块符号时只开放 UI/测试真正需要的 `public` API；不要为了测试暴露生产 API。

## 构建与验证

- 提交前运行 `just check`（`just test` + `just build`）。
- 涉及界面、通知或登录项时运行 `just dev` 做手动验证，并在提交/PR 中说明验证范围。
- 涉及构建或发版时再验证 `just package`、`just inspect`，并检查 `docs/build.md`。
- 真正的系统通知、菜单栏图标和登录项授权无法完全由单元测试覆盖，改动时要说明没有自动验证的部分。

## 测试规范

- 测试使用独立 `UserDefaults` suite，并在 teardown 清理；不依赖 `.standard`。
- 通过 `OnTimeCore(defaults:notificationCenter:now:calendar:)` 注入隔离依赖；需要观察通知时使用 `testingNotificationRequest`，不发送真实通知。
- 优先验证行为：时间边界、紧急度阈值、提醒频率、每日下一次时间、恢复/退出/停止语义、损坏数据保护。
- 测试不请求真实通知权限，不修改用户的真实任务或偏好。

## PR 规范

- 标题使用 Conventional Commits；使用 `.github/PULL_REQUEST_TEMPLATE.md`。
- 不提交 `.build/`、`dist/`、本地压缩包或临时文件。
- 不手改 release-please 维护的 `CHANGELOG.md`。
- 不添加 AI 署名（如 `Co-Authored-By`、`Generated with`）。
- 默认使用 squash merge，除非维护者明确要求其他方式。

## 发版规范

- 合入 main 的 Conventional Commits 由 release-please 汇总为版本 PR；合并后创建 `vX.Y.Z` 标签和 GitHub Release 草稿。
- release workflow 在标签上运行 `just check` 与 `just package`，注入 `VERSION`/`BUILD_NUMBER`，并上传 ZIP 与 `SHA256SUMS`。
- 发布前确认草稿内容、版本号和资产；不手改 `CHANGELOG.md`。
- `just release` 只是本机安装更新，不是 Apple 公证分发；`just notarize` 需要显式提供证书与公证凭据。
