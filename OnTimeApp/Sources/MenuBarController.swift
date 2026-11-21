//
//  MenuBarController.swift
//  OnTime
//
//  Menu bar tray — subscribes to OnTimeCore, shows seconds-level countdown.
//

import Cocoa
import Combine
import SwiftUI

enum MenuBarAppearance {
    static func textColor(for urgency: CountdownUrgency) -> NSColor {
        switch urgency {
        case .normal: return .labelColor
        case .warning: return .systemOrange
        case .critical: return .systemRed
        }
    }

    static func title(time: TimeRemaining, state: CountdownState, font: NSFont) -> NSAttributedString {
        let urgency = CountdownUrgency.level(state: state, remaining: time.totalSeconds)
        return NSAttributedString(string: state == .finished ? "时间到" : time.compactString, attributes: [
            .font: font, .foregroundColor: textColor(for: urgency)
        ])
    }

    static func image(for state: CountdownState) -> NSImage? {
        let symbol = state == .paused ? "pause.circle" : state == .finished ? "checkmark.circle" : "timer"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "倒计时")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .regular))
        image?.size = NSSize(width: 14, height: 14)
        image?.isTemplate = true
        return image
    }
}

final class MenuBarController: NSObject {

    private let core: OnTimeCore
    private let onOpenSettings: (SettingsPage) -> Void
    private var statusItem: NSStatusItem!
    private var popover: NSPopover?
    private var cancellables = Set<AnyCancellable>()
    private var showingDays = false
    private let titleFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)

    init(core: OnTimeCore, onOpenSettings: @escaping (SettingsPage) -> Void) {
        self.core = core
        self.onOpenSettings = onOpenSettings
        super.init()
        setupStatusItem()
        observeCore()
    }

    deinit {
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
    }

    #if COUNTDOWN_TESTING
    var testingStatusItem: NSStatusItem { statusItem }
    #endif

    // MARK: - Setup

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: lengthFor(showingDays: false))

        if let button = statusItem.button {
            button.title = "--:--:--"
            button.image = MenuBarAppearance.image(for: .idle)
            button.imagePosition = .imageLeft
            button.imageScaling = .scaleProportionallyDown
            button.alignment = .right
            button.font = titleFont
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        // Do NOT assign statusItem.menu — it would hijack all clicks.
        // We handle left/right click manually in statusItemClicked().
    }

    private func lengthFor(showingDays: Bool) -> CGFloat {
        // Real template icon + fixed gap; no emoji glyph is included in the measured text.
        let text = showingDays ? "999d 23:59:59" : "23:59:59"
        return (text as NSString).size(withAttributes: [.font: titleFont]).width + 14 + 6 + 16
    }

    // MARK: - Click handling

    @objc private func statusItemClicked() {
        let event = NSApp.currentEvent

        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.option) == true {
            // Right-click or Option+click → show context menu
            showContextMenu()
        } else {
            // Left-click → toggle settings popover
            togglePopover()
        }
    }

    // MARK: - Context menu (right-click)

    private func showContextMenu() {
        let menu = NSMenu()

        let quickItem = menu.addItem(withTitle: "快速倒计时", action: #selector(openPopoverFromMenu), keyEquivalent: "")
        quickItem.target = self

        let settingsItem = menu.addItem(withTitle: "设置…", action: #selector(openSettingsWindow), keyEquivalent: ",")
        settingsItem.target = self

        menu.addItem(.separator())

        let quitItem = menu.addItem(withTitle: "退出", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self

        popover?.performClose(nil)
        if let button = statusItem.button {
            menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.minX, y: button.bounds.minY), in: button)
        }
    }

    // MARK: - Observe core

    private func observeCore() {
        core.$timeRemaining
            .receive(on: RunLoop.main)
            .sink { [weak self] time in
                self?.updateDisplay(time: time)
            }
            .store(in: &cancellables)

        core.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                self?.updateState(state: state)
            }
            .store(in: &cancellables)
    }

    private func updateDisplay(time: TimeRemaining) {
        guard let button = statusItem.button else { return }

        // Adjust width only when crossing the day boundary, not every second.
        let needsDays = time.days > 0
        if needsDays != showingDays {
            showingDays = needsDays
            statusItem.length = lengthFor(showingDays: needsDays)
        }

        // Apply to the whole text, including separators/days. Normal state explicitly clears stale warning colors.
        button.attributedTitle = MenuBarAppearance.title(time: time, state: core.state, font: titleFont)
        button.image = MenuBarAppearance.image(for: core.state)
        let urgency = CountdownUrgency.level(state: core.state, remaining: time.totalSeconds)
        let warning = urgency == .normal ? "" : "，\(urgency.accessibilityDescription)"
        button.setAccessibilityLabel(core.state == .finished ? "倒计时已结束" : "倒计时，剩余 \(time.descriptiveString)\(warning)")
        button.toolTip = core.state == .finished ? "倒计时已结束" : "剩余 \(time.descriptiveString)\(warning)"
    }

    private func updateState(state: CountdownState) {
        updateDisplay(time: core.timeRemaining)
    }

    // MARK: - Popover

    @objc private func togglePopover() {
        if let popover, popover.isShown {
            popover.performClose(nil)
        } else {
            openPopover()
        }
    }

    @objc private func openPopoverFromMenu() {
        DispatchQueue.main.async { [weak self] in
            self?.openPopover()
        }
    }

    @objc private func openSettingsWindow() {
        openSettings(page: .countdown)
    }

    private func openSettings(page: SettingsPage) {
        popover?.performClose(nil)
        // Defer until the menu/popover finishes closing, then focus the window.
        DispatchQueue.main.async { [weak self] in
            self?.onOpenSettings(page)
        }
    }

    private func openPopover() {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }

        // Activate the app so the popover receives interaction events
        NSApp.activate(ignoringOtherApps: true)

        let popover = NSPopover()
        popover.behavior = .transient
        let hosting = NSHostingController(
            rootView: SettingsView(core: core, onOpenSettings: { [weak self] page in
                self?.openSettings(page: page)
            })
        )
        popover.contentViewController = hosting
        popover.contentSize = hosting.view.fittingSize
        popover.show(relativeTo: statusItem.button!.bounds, of: statusItem.button!, preferredEdge: .minY)
        self.popover = popover
    }

    // MARK: - Quit

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
