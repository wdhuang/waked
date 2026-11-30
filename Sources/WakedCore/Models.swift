import Foundation

public enum PowerSource: Equatable, Sendable {
    case ac(wattage: Int?)
    case battery(percent: Int?)
    case unknown

    public var isAC: Bool {
        if case .ac = self {
            return true
        }
        return false
    }
}

public struct SystemSnapshot: Equatable, Sendable {
    public var powerSource: PowerSource
    public var isLidClosed: Bool
    public var hasExternalDisplay: Bool

    public init(
        powerSource: PowerSource = .unknown,
        isLidClosed: Bool = false,
        hasExternalDisplay: Bool = false
    ) {
        self.powerSource = powerSource
        self.isLidClosed = isLidClosed
        self.hasExternalDisplay = hasExternalDisplay
    }

    public var isOnAC: Bool {
        powerSource.isAC
    }
}

public enum WakeDuration: Equatable, Hashable, Sendable {
    case indefinite
    case minutes(Int)

    public static let presets: [WakeDuration] = [
        .indefinite,
        .minutes(30),
        .minutes(60),
        .minutes(120),
    ]

    public var timeInterval: TimeInterval? {
        switch self {
        case .indefinite:
            return nil
        case .minutes(let mins):
            return TimeInterval(mins * 60)
        }
    }

    public var title: String {
        switch self {
        case .indefinite:
            return "Indefinite"
        case .minutes(let mins):
            if mins >= 60, mins % 60 == 0 {
                let hours = mins / 60
                return hours == 1 ? "1 hour" : "\(hours) hours"
            }
            return "\(mins) min"
        }
    }
}

public enum AssertionMode: Equatable, Sendable {
    case none
    case systemSleepOnly
    case systemAndDisplaySleep

    public var descriptionText: String {
        switch self {
        case .none:
            return "None"
        case .systemSleepOnly:
            return "PreventSystemSleep"
        case .systemAndDisplaySleep:
            return "PreventSystemSleep + Display"
        }
    }
}

public struct ActiveAssertionInfo: Equatable, Sendable {
    public var mode: AssertionMode
    public var systemAssertionID: UInt32?
    public var displayAssertionID: UInt32?

    public init(
        mode: AssertionMode = .none,
        systemAssertionID: UInt32? = nil,
        displayAssertionID: UInt32? = nil
    ) {
        self.mode = mode
        self.systemAssertionID = systemAssertionID
        self.displayAssertionID = displayAssertionID
    }

    public static let none = ActiveAssertionInfo(mode: .none)
}

public protocol AssertionControlling: AnyObject {
    var activeInfo: ActiveAssertionInfo { get }
    func apply(mode: AssertionMode) -> Result<ActiveAssertionInfo, Error>
}
