import CoreGraphics
import Foundation
import IOKit
import IOKit.ps
import WakedCore

final class PowerMonitor {
    var onSnapshotChange: ((SystemSnapshot) -> Void)?

    private var powerRunLoopSource: CFRunLoopSource?
    private var notificationPort: IONotificationPortRef?
    private var rootDomainInterestNotifier: io_object_t = 0
    private var displayCallbackRegistered = false
    private var lastSnapshot: SystemSnapshot?

    deinit {
        stop()
    }

    func start() {
        registerPowerSourceCallback()
        registerClamshellInterestCallback()
        registerDisplayReconfigurationCallback()
        emitCurrentSnapshot(force: true)
    }

    func stop() {
        if let source = powerRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            powerRunLoopSource = nil
        }
        if rootDomainInterestNotifier != 0 {
            IOObjectRelease(rootDomainInterestNotifier)
            rootDomainInterestNotifier = 0
        }
        if let port = notificationPort {
            let runLoopSource = IONotificationPortGetRunLoopSource(port).takeUnretainedValue()
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
            IONotificationPortDestroy(port)
            notificationPort = nil
        }
        if displayCallbackRegistered {
            let context = Unmanaged.passUnretained(self).toOpaque()
            CGDisplayRemoveReconfigurationCallback(PowerMonitor.displayReconfigCallback, context)
            displayCallbackRegistered = false
        }
    }

    func currentSnapshot() -> SystemSnapshot {
        SystemSnapshot(
            powerSource: readPowerSource(),
            isLidClosed: readClamshellState(),
            hasExternalDisplay: readHasExternalDisplay()
        )
    }

    func refresh() {
        emitCurrentSnapshot(force: false)
    }

    private func emitCurrentSnapshot(force: Bool) {
        let snapshot = currentSnapshot()
        if force || snapshot != lastSnapshot {
            lastSnapshot = snapshot
            onSnapshotChange?(snapshot)
        }
    }

    // MARK: - Power Source (IOPS)

    private func registerPowerSourceCallback() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let unmanagedSource = IOPSNotificationCreateRunLoopSource(
            PowerMonitor.powerSourceCallback,
            context
        ) else {
            return
        }
        let source = unmanagedSource.takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        powerRunLoopSource = source
    }

    private static let powerSourceCallback: IOPowerSourceCallbackType = { context in
        guard let context else { return }
        let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
        DispatchQueue.main.async {
            monitor.emitCurrentSnapshot(force: false)
        }
    }

    private func readPowerSource() -> PowerSource {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            return .unknown
        }

        let providingType = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        if providingType == kIOPSACPowerValue as String {
            let wattage = readExternalAdapterWattage()
            return .ac(wattage: wattage)
        }

        if let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for item in list {
                guard let desc = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue() as? [String: Any] else {
                    continue
                }
                if let state = desc[kIOPSPowerSourceStateKey as String] as? String,
                   state == kIOPSACPowerValue as String {
                    return .ac(wattage: readExternalAdapterWattage())
                }
                if let current = desc[kIOPSCurrentCapacityKey as String] as? Int,
                   let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int,
                   maxCap > 0 {
                    let pct = Int((Double(current) / Double(maxCap) * 100.0).rounded())
                    return .battery(percent: pct)
                }
            }
        }

        if providingType == kIOPSBatteryPowerValue as String {
            return .battery(percent: nil)
        }

        return .unknown
    }

    private func readExternalAdapterWattage() -> Int? {
        guard let details = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any] else {
            return nil
        }
        return details[kIOPSPowerAdapterWattsKey as String] as? Int
    }

    // MARK: - Clamshell State (IOPMrootDomain)

    private func registerClamshellInterestCallback() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }

        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        let runLoopSource = IONotificationPortGetRunLoopSource(port).takeUnretainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)

        let context = Unmanaged.passUnretained(self).toOpaque()
        var notifier: io_object_t = 0
        let kr = IOServiceAddInterestNotification(
            port,
            service,
            kIOGeneralInterest,
            PowerMonitor.clamshellInterestCallback,
            context,
            &notifier
        )
        if kr == KERN_SUCCESS {
            notificationPort = port
            rootDomainInterestNotifier = notifier
        } else {
            IONotificationPortDestroy(port)
        }
    }

    private static let clamshellInterestCallback: IOServiceInterestCallback = { context, _, _, _ in
        guard let context else { return }
        let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
        DispatchQueue.main.async {
            monitor.emitCurrentSnapshot(force: false)
        }
    }

    private func readClamshellState() -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }

        guard let prop = IORegistryEntryCreateCFProperty(
            service,
            "AppleClamshellState" as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() else {
            return false
        }
        return (prop as? Bool) ?? false
    }

    // MARK: - External Display (CoreGraphics)

    private func registerDisplayReconfigurationCallback() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let err = CGDisplayRegisterReconfigurationCallback(PowerMonitor.displayReconfigCallback, context)
        if err == .success {
            displayCallbackRegistered = true
        }
    }

    private static let displayReconfigCallback: CGDisplayReconfigurationCallBack = { _, flags, context in
        guard let context else { return }
        // Wait until reconfiguration completes (ignore beginConfigurationFlag)
        if flags.contains(.beginConfigurationFlag) {
            return
        }
        let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
        DispatchQueue.main.async {
            monitor.emitCurrentSnapshot(force: false)
        }
    }

    private func readHasExternalDisplay() -> Bool {
        var displayCount: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &displayCount) == .success, displayCount > 0 else {
            return false
        }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        guard CGGetActiveDisplayList(displayCount, &displays, &displayCount) == .success else {
            return false
        }
        return displays.contains { CGDisplayIsBuiltin($0) == 0 }
    }
}
