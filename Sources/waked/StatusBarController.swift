import AppKit
import Foundation
import WakedCore

final class StatusBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let stateMachine: WakedStateMachine
    private let powerMonitor: PowerMonitor
    private let preferences: PreferencesStore
    private let launchAtLogin: LaunchAtLoginManager

    private lazy var menu: NSMenu = {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        return menu
    }()

    private var expirationTimer: Timer?
    private var menuRefreshTimer: Timer?

    private weak var primaryStatusMenuItem: NSMenuItem?
    private weak var detailStatusMenuItem: NSMenuItem?
    private weak var toggleMenuItem: NSMenuItem?
    private weak var durationParentMenuItem: NSMenuItem?

    init(
        stateMachine: WakedStateMachine,
        powerMonitor: PowerMonitor,
        preferences: PreferencesStore,
        launchAtLogin: LaunchAtLoginManager
    ) {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.stateMachine = stateMachine
        self.powerMonitor = powerMonitor
        self.preferences = preferences
        self.launchAtLogin = launchAtLogin
        super.init()

        configureButton()
        updateUI()
    }

    deinit {
        expirationTimer?.invalidate()
        menuRefreshTimer?.invalidate()
    }

    func updateUI() {
        updateStatusIconAndTooltip()
        rescheduleExpirationTimer()
    }

    // MARK: - Status Item Configuration

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(handleStatusBarClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            toggleProtection()
            return
        }

        let isContextClick = event.type == .rightMouseUp || event.modifierFlags.contains(.control)
        if isContextClick {
            openContextMenu()
        } else {
            toggleProtection()
        }
    }

    private func toggleProtection() {
        powerMonitor.refresh()
        stateMachine.toggleEnabled()
        preferences.isEnabled = stateMachine.isEnabled
        updateUI()
    }

    private func openContextMenu() {
        powerMonitor.refresh()
        stateMachine.checkExpiration()
        rebuildMenu()

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        startMenuRefreshTimer()
    }

    func menuDidClose(_ menu: NSMenu) {
        stopMenuRefreshTimer()
        // Restore nil so subsequent left-clicks trigger toggleProtection directly.
        statusItem.menu = nil
    }

    private func startMenuRefreshTimer() {
        stopMenuRefreshTimer()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refreshOpenMenuItems()
        }
        RunLoop.main.add(timer, forMode: .common)
        menuRefreshTimer = timer
    }

    private func stopMenuRefreshTimer() {
        menuRefreshTimer?.invalidate()
        menuRefreshTimer = nil
    }

    private func refreshOpenMenuItems() {
        let wasEnabled = stateMachine.isEnabled
        stateMachine.checkExpiration()
        if wasEnabled != stateMachine.isEnabled {
            preferences.isEnabled = stateMachine.isEnabled
            updateUI()
        }

        let now = Date()
        primaryStatusMenuItem?.title = WakedStatusFormatter.primaryStatusLine(
            state: stateMachine.state,
            snapshot: stateMachine.snapshot
        )

        if let detailLine = WakedStatusFormatter.detailStatusLine(state: stateMachine.state, now: now) {
            detailStatusMenuItem?.title = detailLine
            detailStatusMenuItem?.isHidden = false
        } else {
            detailStatusMenuItem?.isHidden = true
        }

        toggleMenuItem?.state = stateMachine.isEnabled ? .on : .off
        durationParentMenuItem?.title = WakedStatusFormatter.durationMenuTitle(
            state: stateMachine.state,
            selectedDuration: stateMachine.selectedDuration,
            now: now
        )
        if let submenu = durationParentMenuItem?.submenu {
            for item in submenu.items {
                if let preset = item.representedObject as? WakeDuration {
                    item.state = (stateMachine.isEnabled && stateMachine.selectedDuration == preset) ? .on : .off
                }
            }
        }
    }

    // MARK: - Icon & Tooltip

    private func updateStatusIconAndTooltip() {
        guard let button = statusItem.button else { return }

        let symbolName: String
        let alpha: CGFloat
        let accessibilityDescription: String

        switch stateMachine.state {
        case .activeOnAC:
            symbolName = "bolt.fill"
            alpha = 1.0
            accessibilityDescription = "waked: Active"
        case .standbyOnBattery:
            symbolName = "bolt.slash"
            alpha = 0.65
            accessibilityDescription = "waked: Standby"
        case .disabled:
            symbolName = "moon.zzz"
            alpha = 0.6
            accessibilityDescription = "waked: Off"
        case .error:
            symbolName = "exclamationmark.triangle"
            alpha = 1.0
            accessibilityDescription = "waked: Error"
        }

        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityDescription)?
            .withSymbolConfiguration(config) {
            image.isTemplate = true
            button.image = image
        } else {
            button.title = stateMachine.state.isProtecting ? "⚡" : "☾"
        }

        button.alphaValue = alpha
        button.toolTip = WakedStatusFormatter.tooltip(
            state: stateMachine.state,
            snapshot: stateMachine.snapshot
        )
    }

    // MARK: - Native NSMenu

    private func rebuildMenu() {
        menu.removeAllItems()

        let now = Date()
        let primaryLine = WakedStatusFormatter.primaryStatusLine(
            state: stateMachine.state,
            snapshot: stateMachine.snapshot
        )
        let primaryItem = NSMenuItem(title: primaryLine, action: nil, keyEquivalent: "")
        primaryItem.isEnabled = false
        menu.addItem(primaryItem)
        primaryStatusMenuItem = primaryItem

        let detailLine = WakedStatusFormatter.detailStatusLine(state: stateMachine.state, now: now)
        let detailItem = NSMenuItem(title: detailLine ?? "", action: nil, keyEquivalent: "")
        detailItem.isEnabled = false
        detailItem.isHidden = (detailLine == nil)
        menu.addItem(detailItem)
        detailStatusMenuItem = detailItem

        menu.addItem(.separator())

        // Main AC Protection Toggle
        let toggleItem = NSMenuItem(
            title: "Keep Awake on AC",
            action: #selector(handleToggleProtectionMenuItem),
            keyEquivalent: ""
        )
        toggleItem.target = self
        toggleItem.state = stateMachine.isEnabled ? .on : .off
        menu.addItem(toggleItem)
        toggleMenuItem = toggleItem

        // Duration Submenu
        let durationParent = NSMenuItem(
            title: WakedStatusFormatter.durationMenuTitle(
                state: stateMachine.state,
                selectedDuration: stateMachine.selectedDuration,
                now: now
            ),
            action: nil,
            keyEquivalent: ""
        )
        let durationSubmenu = NSMenu()
        durationSubmenu.autoenablesItems = false
        for preset in WakeDuration.presets {
            let item = NSMenuItem(
                title: preset.title,
                action: #selector(handleSelectDuration(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = preset
            item.state = (stateMachine.isEnabled && stateMachine.selectedDuration == preset) ? .on : .off
            durationSubmenu.addItem(item)
        }
        durationParent.submenu = durationSubmenu
        menu.addItem(durationParent)
        durationParentMenuItem = durationParent

        menu.addItem(.separator())

        // Allow Display Sleep Toggle
        let displaySleepItem = NSMenuItem(
            title: "Allow Display Sleep",
            action: #selector(handleToggleAllowDisplaySleep),
            keyEquivalent: ""
        )
        displaySleepItem.target = self
        displaySleepItem.state = stateMachine.allowDisplaySleep ? .on : .off
        menu.addItem(displaySleepItem)

        // Launch at Login Toggle
        let launchItem = NSMenuItem(
            title: "Launch at Login",
            action: #selector(handleToggleLaunchAtLogin),
            keyEquivalent: ""
        )
        launchItem.target = self
        launchItem.state = launchAtLogin.isEnabled ? .on : .off
        if !launchAtLogin.isAvailable {
            launchItem.toolTip = LaunchAtLoginError.notAppBundle.localizedDescription
        }
        menu.addItem(launchItem)

        menu.addItem(.separator())

        // Copy pmset verification command
        let copyVerifyItem = NSMenuItem(
            title: "Copy pmset Check",
            action: #selector(handleCopyVerifyCommand),
            keyEquivalent: ""
        )
        copyVerifyItem.target = self
        menu.addItem(copyVerifyItem)

        // Quit
        let quitItem = NSMenuItem(
            title: "Quit waked",
            action: #selector(handleQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - Menu Actions

    @objc private func handleToggleProtectionMenuItem() {
        toggleProtection()
    }

    @objc private func handleSelectDuration(_ sender: NSMenuItem) {
        guard let duration = sender.representedObject as? WakeDuration else { return }
        powerMonitor.refresh()
        stateMachine.setDuration(duration)
        preferences.isEnabled = stateMachine.isEnabled
        updateUI()
    }

    @objc private func handleToggleAllowDisplaySleep() {
        let next = !stateMachine.allowDisplaySleep
        stateMachine.setAllowDisplaySleep(next)
        preferences.allowDisplaySleep = next
        updateUI()
    }

    @objc private func handleToggleLaunchAtLogin() {
        let targetState = !launchAtLogin.isEnabled
        do {
            try launchAtLogin.setEnabled(targetState)
        } catch {
            presentAlert(title: "Launch at Login Unavailable", message: error.localizedDescription)
        }
    }

    @objc private func handleCopyVerifyCommand() {
        let command = #"pmset -g assertions | grep -E "PreventSystemSleep|PreventUserIdleDisplaySleep|waked""#
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(command, forType: .string)
    }

    @objc private func handleQuit() {
        NSApp.terminate(nil)
    }

    // MARK: - Expiration Timer (Only active when timed mode is selected)

    private func rescheduleExpirationTimer() {
        expirationTimer?.invalidate()
        expirationTimer = nil

        guard case .activeOnAC(_, let expiresAt?, _) = stateMachine.state else {
            return
        }

        let delay = max(1.0, expiresAt.timeIntervalSinceNow)
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.stateMachine.checkExpiration()
            self.preferences.isEnabled = self.stateMachine.isEnabled
            self.updateUI()
        }
        RunLoop.main.add(timer, forMode: .common)
        expirationTimer = timer
    }

    private func presentAlert(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
