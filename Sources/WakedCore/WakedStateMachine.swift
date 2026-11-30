import Foundation

public enum WakedOperationalState: Equatable {
    case disabled
    case standbyOnBattery
    case activeOnAC(since: Date, expiresAt: Date?, assertion: ActiveAssertionInfo)
    case error(String)

    public var isProtecting: Bool {
        if case .activeOnAC = self {
            return true
        }
        return false
    }
}

public final class WakedStateMachine {
    public private(set) var isEnabled: Bool
    public private(set) var allowDisplaySleep: Bool
    public private(set) var selectedDuration: WakeDuration
    public private(set) var snapshot: SystemSnapshot
    public private(set) var state: WakedOperationalState = .disabled

    public var onStateChange: ((WakedOperationalState) -> Void)?

    private let assertionController: AssertionControlling
    private let now: () -> Date
    private var activeSince: Date?
    private var expiresAt: Date?

    public init(
        assertionController: AssertionControlling,
        initialSnapshot: SystemSnapshot = SystemSnapshot(),
        isEnabled: Bool = true,
        allowDisplaySleep: Bool = true,
        selectedDuration: WakeDuration = .indefinite,
        now: @escaping () -> Date = Date.init
    ) {
        self.assertionController = assertionController
        self.snapshot = initialSnapshot
        self.isEnabled = isEnabled
        self.allowDisplaySleep = allowDisplaySleep
        self.selectedDuration = selectedDuration
        self.now = now

        if isEnabled, let interval = selectedDuration.timeInterval {
            self.expiresAt = now().addingTimeInterval(interval)
        }
        reconcile()
    }

    public func toggleEnabled() {
        setEnabled(!isEnabled)
    }

    public func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        if enabled {
            if let interval = selectedDuration.timeInterval {
                expiresAt = now().addingTimeInterval(interval)
            } else {
                expiresAt = nil
            }
        } else {
            expiresAt = nil
            activeSince = nil
        }
        reconcile()
    }

    public func setAllowDisplaySleep(_ allow: Bool) {
        allowDisplaySleep = allow
        reconcile()
    }

    public func setDuration(_ duration: WakeDuration) {
        selectedDuration = duration
        if !isEnabled {
            isEnabled = true
        }
        if let interval = duration.timeInterval {
            expiresAt = now().addingTimeInterval(interval)
        } else {
            expiresAt = nil
        }
        reconcile()
    }

    public func updateSnapshot(_ newSnapshot: SystemSnapshot) {
        snapshot = newSnapshot
        reconcile()
    }

    public func checkExpiration() {
        guard isEnabled, let expiresAt else { return }
        if now() >= expiresAt {
            isEnabled = false
            selectedDuration = .indefinite
            self.expiresAt = nil
            activeSince = nil
            reconcile()
        }
    }

    public func shutdown() {
        _ = assertionController.apply(mode: .none)
        activeSince = nil
        expiresAt = nil
        setState(.disabled)
    }

    private func reconcile() {
        if isEnabled, let expiresAt, now() >= expiresAt {
            isEnabled = false
            selectedDuration = .indefinite
            self.expiresAt = nil
            activeSince = nil
        }

        guard isEnabled else {
            _ = assertionController.apply(mode: .none)
            activeSince = nil
            setState(.disabled)
            return
        }

        guard snapshot.isOnAC else {
            _ = assertionController.apply(mode: .none)
            activeSince = nil
            setState(.standbyOnBattery)
            return
        }

        let desiredMode: AssertionMode = allowDisplaySleep ? .systemSleepOnly : .systemAndDisplaySleep
        switch assertionController.apply(mode: desiredMode) {
        case .success(let info):
            if activeSince == nil {
                activeSince = now()
            }
            setState(.activeOnAC(since: activeSince ?? now(), expiresAt: expiresAt, assertion: info))
        case .failure(let error):
            activeSince = nil
            setState(.error(error.localizedDescription))
        }
    }

    private func setState(_ newState: WakedOperationalState) {
        state = newState
        onStateChange?(newState)
    }
}
