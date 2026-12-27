<p align="center"><img src="docs/app-icon.png" width="80" height="80" alt="OnTime 图标"></p>

# OnTime

**菜单栏里的倒计时，到点提醒你。**

OnTime 是一个常驻 macOS 菜单栏的倒计时工具：选一个截止时间，菜单栏持续显示剩余时间，到点发送系统通知。它使用原生 AppKit 与 SwiftUI 编写，不联网，也不上传数据。

[下载 OnTime](https://github.com/tcp404/OnTime/releases/latest) · [功能](#功能) · [使用](#使用) · [从源码运行](#从源码运行)

[![License: MITNC-1.1](https://img.shields.io/badge/License-MITNC--1.1-red.svg)](LICENSE)

## 功能

- **倒计时与通知**：到点通知、定期进度提醒与提醒声音；频率可选智能自适应、每分钟、每 5 分钟、每 15 分钟或每小时。
- **菜单栏预警**：运行中，剩余 10 分钟内菜单栏文字变橙色，最后 1 分钟变红色；颜色预警独立于通知开关。
- **每日重复**：按本地时钟每天自动续跑下一次；停止倒计时会取消后续重复，关闭重复开关只影响下一天。
- **快捷面板与设置**：左键打开快捷面板，设置截止时间、开始或停止；右键打开菜单，可进入独立设置窗口（倒计时 / 提醒 / 通用）。
- **本机保存**：当前任务按绝对截止时间自动保存在本机，退出或重启后继续；停止倒计时才会取消自动恢复。
- **登录时启动**：通过系统登录项管理；需要先在 `/Applications` 或 `~/Applications` 安装。
- **不占 Dock**：只显示在菜单栏。

## 使用

1. 从[发布页](https://github.com/tcp404/OnTime/releases/latest)下载 `OnTime-macOS-arm64.zip` 并解压。
2. 将 `OnTime.app` 移到「应用程序」。
3. 启动后点击菜单栏图标，选择截止时间并点击「开始倒计时」。

首次使用需要允许通知。若要在登录时自动启动，请先把应用放入「应用程序」，再到「设置 → 通用」打开「登录时启动 OnTime」并按系统提示允许。

> 当前发布包使用 ad-hoc 签名，未经过 Apple 公证。首次打开如被系统拦截，请在 Finder 中右键选择「打开」，或按系统提示前往「隐私与安全性」允许。需要 macOS 13 或更高版本，以及 Apple Silicon Mac。

## 从源码运行

需要 macOS 13+、Xcode 26 或更高版本（含 macOS 26 SDK）和 [just](https://github.com/casey/just)。

```bash
just test     # 运行核心测试
just check    # 运行测试并构建
just build    # 编译并打包 dist/OnTime.app
just dev      # 构建并启动
```

完整命令见 `just --list`。构建与发版细节在 [docs/build.md](docs/build.md)，开发约定在 [docs/development.md](docs/development.md)，架构说明在 [docs/architecture.md](docs/architecture.md)。交互设计稿保留在 [docs/design/design-wireframe.html](docs/design/design-wireframe.html)。

## 许可证

本项目以 [MITNC-1.1](LICENSE) 发布：[MIT + No Capture License](https://github.com/the-shop/mitnc)。它保留 MIT 式的使用、修改、分发与商用权利，但将协议定义的 Excluded Party 排除在外；这是 source-available 许可，不是 OSI 开源许可。
