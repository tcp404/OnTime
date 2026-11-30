# OnTime — Mac 菜单栏倒计时
# justfile: build, start, stop, restart, clean, rebuild, dev, release

APP_NAME := "OnTime"
SRC_DIR  := "OnTimeApp"
SWIFT_DIR := SRC_DIR + "/Sources"
RESOURCE_DIR := SRC_DIR + "/Resources"
BUILD_DIR := "build"
APP_BUNDLE := BUILD_DIR + "/" + APP_NAME + ".app"
INSTALL_DIR := "/Applications"
INSTALLED_APP := INSTALL_DIR + "/" + APP_NAME + ".app"
# 显式列出应用入口与组件，不把带顶层代码的图标生成器编进应用
SWIFT_FILES := SWIFT_DIR + "/OnTimeApp.swift " + SWIFT_DIR + "/OnTimeCore.swift " + SWIFT_DIR + "/MenuBarController.swift " + SWIFT_DIR + "/SettingsView.swift"

# 默认：列出可用命令
default:
    @just --list

# ============================================

# 重新生成应用图标（成品保存在 Resources，不受 clean 影响）
icon:
    @mkdir -p {{BUILD_DIR}}
    xcrun swift {{SWIFT_DIR}}/GenerateAppIcon.swift {{RESOURCE_DIR}} {{BUILD_DIR}}
    iconutil -c icns {{BUILD_DIR}}/AppIcon.iconset -o {{RESOURCE_DIR}}/AppIcon.icns

# 编译 → 打包 .app
build:
    @mkdir -p {{BUILD_DIR}}
    @echo "==> Compiling..."
    swiftc \
        -target arm64-apple-macos13 \
        -sdk "$(xcrun --show-sdk-path)" \
        -O \
        -o {{BUILD_DIR}}/{{APP_NAME}} \
        {{SWIFT_FILES}} \
        -framework Cocoa \
        -framework SwiftUI \
        -framework UserNotifications \
        -framework ServiceManagement
    @echo "==> Packaging .app bundle..."
    @mkdir -p {{APP_BUNDLE}}/Contents/MacOS
    @mkdir -p {{APP_BUNDLE}}/Contents/Resources
    @cp {{BUILD_DIR}}/{{APP_NAME}} {{APP_BUNDLE}}/Contents/MacOS/{{APP_NAME}}
    @cp {{SRC_DIR}}/Info.plist {{APP_BUNDLE}}/Contents/Info.plist
    @cp {{RESOURCE_DIR}}/AppIcon.icns {{APP_BUNDLE}}/Contents/Resources/AppIcon.icns
    @echo "==> Code signing (ad-hoc)..."
    codesign --force --sign - {{APP_BUNDLE}}
    codesign --verify --strict {{APP_BUNDLE}}
    @echo "==> Done: {{APP_BUNDLE}}"

# 清理构建产物
clean:
    rm -rf {{BUILD_DIR}}
    @echo "==> Cleaned"

# 重新编译
rebuild: clean build

# ============================================

# 启动应用（应用在启动回调中注册当前bundle及加载图标）
start:
    open {{APP_BUNDLE}}
    @echo "==> Started"

# 结束应用进程（保存中的任务下次仍会恢复；取消任务请在面板点「停止倒计时」）
stop:
    @-pkill -x {{APP_NAME}} 2>/dev/null || true
    @echo "==> Stopped"

# 重启应用（先杀掉旧进程再启动）
restart: stop start


# ============================================

# 编辑后快速验证（仍使用 build 中的应用）
dev: rebuild restart

# 这不是 Developer ID 签名/Apple 公证流程；用户执行时会覆盖已安装的 OnTime.app
# 本机安装更新：重新构建 → 更新 /Applications/OnTime.app → 重启安装版
release: rebuild
    @test -d "{{INSTALL_DIR}}" && test -w "{{INSTALL_DIR}}" || { echo "Cannot write to {{INSTALL_DIR}}; check directory permissions." >&2; exit 1; }
    @test ! -L "{{INSTALLED_APP}}" || { echo "Refusing to replace a symlink: {{INSTALLED_APP}}" >&2; exit 1; }
    @if [ -e "{{INSTALLED_APP}}" ]; then test -d "{{INSTALLED_APP}}" && test -w "{{INSTALLED_APP}}" && test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' '{{INSTALLED_APP}}/Contents/Info.plist')" = "com.boii.countdown" || { echo "Installed bundle is not writable or is not OnTime: {{INSTALLED_APP}}" >&2; exit 1; }; fi
    just stop
    ditto "{{APP_BUNDLE}}" "{{INSTALLED_APP}}"
    codesign --verify --strict "{{INSTALLED_APP}}"
    open "{{INSTALLED_APP}}"
    @echo "==> Released and started: {{INSTALLED_APP}}"

# 查看 .app bundle 结构
inspect:
    @find {{APP_BUNDLE}} -type f
    @echo "---"
    @file {{APP_BUNDLE}}/Contents/MacOS/{{APP_NAME}}
    @echo "---"
    @plutil -p {{APP_BUNDLE}}/Contents/Info.plist
