//
//  OnTimeApp.swift
//  OnTime
//
//  AppKit entry and window lifecycle. Views share one OnTimeCore.
//

import Cocoa
import SwiftUI
import UserNotifications
import CoreServices
import ServiceManagement

#if !COUNTDOWN_TESTING
@main
final class OnTimeAppMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
#endif

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var core: OnTimeCore!
    private var menuBarController: MenuBarController!
    private var settingsWindowController: SettingsWindowController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Register the current bundle before notification services resolve its app identity.
        // Development rebuilds at the same path can otherwise retain the pre-icon registration.
        let registration = LSRegisterURL(Bundle.main.bundleURL as CFURL, true)
        if registration != noErr { NSLog("App registration failed: %d", registration) }
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = icon
        }
        UNUserNotificationCenter.current().delegate = self
        core = OnTimeCore()
        settingsWindowController = SettingsWindowController(core: core)
        menuBarController = MenuBarController(core: core, onOpenSettings: { [weak self] page in
            self?.settingsWindowController?.openSettings(page: page)
        })
        setupApplicationMenu()
    }

    @objc private func openSettingsWindow() {
        settingsWindowController?.openSettings()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettingsWindow()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Quitting is not the same as explicitly stopping/cancelling the reminder task.
        core?.prepareForTermination()
    }

    // Allow reminders and test notifications to appear while settings has focus.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        var options: UNNotificationPresentationOptions = [.banner]
        if notification.request.content.sound != nil {
            options.insert(.sound)
        }
        completionHandler(options)
    }

    private func setupApplicationMenu() {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "OnTime")
        let settingsItem = appMenu.addItem(withTitle: "设置…", action: #selector(openSettingsWindow), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(.separator())
        let quitItem = appMenu.addItem(withTitle: "退出 OnTime", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quitItem.target = NSApp
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // Standard responder-chain actions for text/date fields in both views.
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu
    }
}

/// Abstract only the system login-item operations so tests never change the user's real login items.
protocol LoginItemManaging {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
    func openSettings()
}

private struct SystemLoginItemService: LoginItemManaging {
    var status: SMAppService.Status { SMAppService.mainApp.status }
    func register() throws { try SMAppService.mainApp.register() }
    func unregister() throws { try SMAppService.mainApp.unregister() }
    func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}

/// The OS is the source of truth. Never auto-register on launch or restore a stale UserDefaults flag.
final class LoginItemController: ObservableObject {
    @Published private(set) var status: SMAppService.Status
    @Published private(set) var errorMessage: String?
    let isInstalledApp: Bool
    private let service: LoginItemManaging

    convenience init() {
        self.init(service: SystemLoginItemService(),
                  isInstalledApp: Self.isInstalledBundle(Bundle.main.bundleURL))
    }

    init(service: LoginItemManaging, isInstalledApp: Bool) {
        self.service = service
        self.isInstalledApp = isInstalledApp
        status = service.status
    }

    static func isInstalledBundle(_ url: URL) -> Bool {
        // Do not register the disposable build/ copy. The installed bundle survives just clean/rebuild.
        let bundle = url.resolvingSymlinksInPath().standardizedFileURL
        let parent = bundle.deletingLastPathComponent()
        let directories = [URL(fileURLWithPath: "/Applications", isDirectory: true),
                           URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).appendingPathComponent("Applications", isDirectory: true)]
        return bundle.pathExtension == "app" && directories.contains {
            $0.resolvingSymlinksInPath().standardizedFileURL.path == parent.path
        }
    }

    /// Pending approval is a registered request, not a successfully enabled login item.
    var isRegistered: Bool { status == .enabled || status == .requiresApproval }
    var canToggle: Bool { isInstalledApp || isRegistered }

    var statusDescription: String {
        switch status {
        case .enabled: return "已开启，下次登录时自动启动"
        case .requiresApproval: return "已添加，需在系统设置中允许"
        case .notRegistered: return "未开启"
        case .notFound: return "系统暂未找到登录项，可重试开启"
        @unknown default: return "请在系统设置中检查登录项"
        }
    }

    func refreshStatus() {
        let updated = service.status
        if updated != status { errorMessage = nil }
        status = updated
    }

    func setEnabled(_ enabled: Bool) {
        refreshStatus()
        errorMessage = nil
        if enabled {
            guard !isRegistered else { return }
            guard isInstalledApp else {
                errorMessage = "请先将 OnTime 安装到应用程序目录，再从安装版开启登录启动。"
                return
            }
        } else if !isRegistered {
            return
        }
        do {
            if enabled { try service.register() } else { try service.unregister() }
            status = service.status
            // Read back the real result instead of optimistically presenting success.
            if enabled && !isRegistered {
                errorMessage = "登录项尚未生效，请检查系统设置或重试。"
            } else if !enabled && isRegistered {
                errorMessage = "登录项尚未关闭，请检查系统设置或重试。"
            }
        } catch {
            status = service.status
            errorMessage = "无法\(enabled ? "开启" : "关闭")登录启动：\(error.localizedDescription)"
        }
    }

    func openSystemSettings() { service.openSettings() }
}

/// Owns only the independent settings window, never the countdown lifecycle.
final class SettingsWindowController: NSWindowController, NSToolbarDelegate {
    let navigation = SettingsNavigation()
    let loginItem: LoginItemController
    private let tabsIdentifier = NSToolbarItem.Identifier("countdown-settings-tabs")

    init(core: OnTimeCore, loginItem: LoginItemController = LoginItemController(), frameAutosaveName: String = "CountdownModernSettings") {
        self.loginItem = loginItem
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: CountdownDesign.windowWidth, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        // Keep a semantic title for Window/Accessibility, but do not draw a second title row.
        window.title = "OnTime · 设置"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unified
        window.backgroundColor = CountdownDesign.pageColor
        window.contentMinSize = NSSize(width: CountdownDesign.windowMinWidth, height: 460)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: DetailedSettingsView(core: core, navigation: navigation, loginItem: loginItem, showsHeader: false))
        super.init(window: window)

        let toolbar = NSToolbar(identifier: "CountdownSettingsHeader")
        toolbar.delegate = self
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        toolbar.displayMode = .iconOnly
        toolbar.centeredItemIdentifiers = [tabsIdentifier]
        toolbar.showsBaselineSeparator = true
        window.toolbar = toolbar
        window.center()
        window.setFrameAutosaveName(frameAutosaveName)
        // Restore position/height, but always start compact even if an older version saved a wide frame.
        var initialFrame = window.frame
        initialFrame.size.width = window.contentMinSize.width
        window.setFrame(initialFrame, display: false)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, tabsIdentifier, .flexibleSpace]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard identifier == tabsIdentifier else { return nil }
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = "设置分类"
        let tabs = NSHostingView(rootView: SettingsTabs(navigation: navigation))
        tabs.frame.size = tabs.fittingSize
        item.view = tabs
        return item
    }

    required init?(coder: NSCoder) {
        fatalError("SettingsWindowController must be initialized with OnTimeCore")
    }

    func openSettings(page: SettingsPage = .countdown) {
        loginItem.refreshStatus()
        navigation.page = page
        NSApp.activate(ignoringOtherApps: true)
        if window?.isMiniaturized == true {
            window?.deminiaturize(nil)
        }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}
