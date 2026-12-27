# AGENTS.md instructions

## 基本约定

- 始终使用简体中文回复。
- 保留用户已有改动。不要执行 `git reset --hard`、`git checkout -- <file>` 等会丢弃改动的命令，除非用户明确要求。
- 不要主动提交或推送，除非用户明确要求。提交必须使用 commit skill 并遵循 Conventional Commits；不要添加 AI 署名（如 `Co-Authored-By`、`Generated with`）。
- 本地操作入口是 `justfile`；提交前至少运行 `just check`（`just test` + `just build`）。

## 开始修改前

- 先阅读 [README.md](README.md)、[docs/architecture.md](docs/architecture.md)、[docs/development.md](docs/development.md)；涉及构建或发版时再读 [docs/build.md](docs/build.md)。
- 用 `git status --short --branch` 确认已有改动和任务边界。
- 涉及界面时先确认 [docs/design/design-wireframe.html](docs/design/design-wireframe.html) 的设计。
- 不要把短期任务过程、聊天记录或临时计划写进长期文档。

## 代码规范

### Swift 与架构边界

- `Sources/OnTimeCore` 只负责倒计时状态、任务持久化、每日重复与通知调度，不依赖 SwiftUI、AppKit；`Sources/OnTime` 负责入口、菜单栏与界面。
- 倒计时状态只能由 `OnTimeCore` 维护；UI 不维护第二份计时器或任务状态。非 running 状态 `timeRemaining` 保持冻结，恢复运行按绝对截止时间继续。
- 新增跨模块符号时只开放 UI/测试真正需要的 `public` API；不要在 core 中引用界面类型。
- 持久化格式是 v1 JSON；修改字段必须兼容旧记录，损坏数据不得被覆盖。已有偏好键与窗口保存键保持兼容，除非用户明确要求迁移。
- 通知频率、600s/60s 颜色预警和每日重复属于产品行为，改动时同步测试与 [docs/architecture.md](docs/architecture.md)。
- 登录时启动只通过 `SMAppService.mainApp`，系统状态是唯一真实来源，不在启动时自动注册，不允许临时构建副本开启。
- 测试使用注入的 `UserDefaults`、时钟、日历与通知中心，不请求真实通知权限、不污染 `.standard`；需要观察通知时使用 `testingNotificationRequest`，不要发送真实通知。
- 新增测试优先验证行为，不验证实现细节；不要为了测试暴露生产 API。

### 构建与生成物

- 应用入口是 `justfile`，构建、图标、签名与版本注入规则在 `scripts/`；CI 调用 `just`，不要在 workflow 中重复压缩包命名、版本或签名规则。
- 修改图标使用 `scripts/MakeIcon.swift`；不要提交 `.build/`、`dist/`、源码内图标二进制或本地压缩包。
- 版本号与 `CHANGELOG.md` 由 release-please 维护；不要手改 `CHANGELOG.md` 或把版本号硬编码进发版脚本。

### 原生桌面界面

- 保持原生菜单栏应用与独立设置窗口的分工；快捷面板和设置窗口共享同一个 `OnTimeCore`。
- 界面改动先用 `docs/design/design-wireframe.html` 对齐设计，再改 Swift 实现；不要重新引入 WebView 或分散的布局样式。
- 通知权限、登录项状态以系统返回为准，不在本地伪造成功状态。

## 文档规则

- 面向用户的说明放 `README.md`；面向维护者的构建、开发和架构约定放 `docs/`。
- 修改配置、目录职责、生成物、构建入口或发版流程时，同步更新对应文档。
- 不要把短期任务过程、聊天记录或临时计划写进长期文档。

## 提交与协作流程

- 任何提交都必须使用 commit skill，并使用 Conventional Commits。
- 提交前确认 staged 文件只包含本次任务相关改动；不要提交 `dist/`、`.build/`、本地配置或临时文件。
- 创建 PR 时使用 `.github/PULL_REQUEST_TEMPLATE.md`，保留 Summary、Impact、Test Plan 和 Checklist。
- 默认使用 squash merge，除非维护者明确要求其他方式。
- 每次推送前确认当前分支、远端和用户意图；不要在用户只要求本地提交时推送。

## 发版

- release-please 根据 main 上的 Conventional Commits 生成版本 PR 和 `CHANGELOG.md`；发版配置在 `release-please-config.json`，不要手改版本记录。
- 版本标签（`vX.Y.Z`）触发 release workflow：测试、构建、打包并上传 ZIP 与 `SHA256SUMS` 到 GitHub Release 草稿。发布前确认草稿内容与资产。
- `just release` 只做本机安装更新，不是 Apple 公证分发；`just notarize` 需要显式提供 `CODESIGN_IDENTITY` 与 `NOTARY_PROFILE`。
