import AppKit
import Foundation
import WakedCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = PreferencesStore()
    private let assertionManager = SleepAssertionManager()
    private let powerMonitor = PowerMonitor()
    private let launchAtLogin = LaunchAtLoginManager()

    private var stateMachine: WakedStateMachine!
    private var statusBarController: StatusBarController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        if isAnotherInstanceRunning() {
            NSApp.terminate(nil)
            return
        }

        let initialSnapshot = powerMonitor.currentSnapshot()
        stateMachine = WakedStateMachine(
            assertionController: assertionManager,
            initialSnapshot: initialSnapshot,
            isEnabled: preferences.isEnabled,
            allowDisplaySleep: preferences.allowDisplaySleep
        )

        statusBarController = StatusBarController(
            stateMachine: stateMachine,
            powerMonitor: powerMonitor,
            preferences: preferences,
            launchAtLogin: launchAtLogin
        )

        stateMachine.onStateChange = { [weak self] _ in
            self?.statusBarController.updateUI()
        }

        powerMonitor.onSnapshotChange = { [weak self] snapshot in
            self?.stateMachine.updateSnapshot(snapshot)
            self?.statusBarController.updateUI()
        }
        powerMonitor.start()

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleSystemWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        powerMonitor.stop()
        stateMachine?.shutdown()
    }

    @objc private func handleSystemWake() {
        powerMonitor.refresh()
        stateMachine.checkExpiration()
        statusBarController.updateUI()
    }

    private func isAnotherInstanceRunning() -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else {
            return false
        }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        return running.contains { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
    }
}
