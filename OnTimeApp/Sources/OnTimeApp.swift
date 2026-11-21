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

/// Owns only the independent settings window, never the countdown lifecycle.
final class SettingsWindowController: NSWindowController, NSToolbarDelegate {
    let navigation = SettingsNavigation()
    private let tabsIdentifier = NSToolbarItem.Identifier("countdown-settings-tabs")

    init(core: OnTimeCore, frameAutosaveName: String = "CountdownModernSettings") {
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
        window.contentViewController = NSHostingController(rootView: DetailedSettingsView(core: core, navigation: navigation, showsHeader: false))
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
        navigation.page = page
        NSApp.activate(ignoringOtherApps: true)
        if window?.isMiniaturized == true {
            window?.deminiaturize(nil)
        }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}
