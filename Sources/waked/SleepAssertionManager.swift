import Foundation
import IOKit.pwr_mgt
import WakedCore

enum SleepAssertionError: LocalizedError {
    case createFailed(type: String, code: IOReturn)

    var errorDescription: String? {
        switch self {
        case .createFailed(let type, let code):
            return "Failed to create \(type) (code: \(code))"
        }
    }
}

final class SleepAssertionManager: AssertionControlling {
    private var systemAssertionID: IOPMAssertionID?
    private var displayAssertionID: IOPMAssertionID?

    private(set) var activeInfo: ActiveAssertionInfo = .none

    deinit {
        releaseAll()
    }

    func apply(mode: AssertionMode) -> Result<ActiveAssertionInfo, Error> {
        switch mode {
        case .none:
            releaseAll()
            return .success(.none)

        case .systemSleepOnly:
            releaseDisplayAssertion()
            do {
                let sysID = try ensureSystemAssertion()
                let info = ActiveAssertionInfo(
                    mode: .systemSleepOnly,
                    systemAssertionID: sysID,
                    displayAssertionID: nil
                )
                activeInfo = info
                return .success(info)
            } catch {
                releaseAll()
                return .failure(error)
            }

        case .systemAndDisplaySleep:
            do {
                let sysID = try ensureSystemAssertion()
                let dispID = try ensureDisplayAssertion()
                let info = ActiveAssertionInfo(
                    mode: .systemAndDisplaySleep,
                    systemAssertionID: sysID,
                    displayAssertionID: dispID
                )
                activeInfo = info
                return .success(info)
            } catch {
                releaseAll()
                return .failure(error)
            }
        }
    }

    private func ensureSystemAssertion() throws -> IOPMAssertionID {
        if let existing = systemAssertionID {
            return existing
        }
        var assertionID: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(
            "PreventSystemSleep" as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "waked: prevent sleep while on AC power" as CFString,
            &assertionID
        )
        guard result == kIOReturnSuccess else {
            throw SleepAssertionError.createFailed(type: "PreventSystemSleep", code: result)
        }
        systemAssertionID = assertionID
        return assertionID
    }

    private func ensureDisplayAssertion() throws -> IOPMAssertionID {
        if let existing = displayAssertionID {
            return existing
        }
        var assertionID: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(
            "PreventUserIdleDisplaySleep" as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "waked: prevent display sleep while on AC power" as CFString,
            &assertionID
        )
        guard result == kIOReturnSuccess else {
            throw SleepAssertionError.createFailed(type: "PreventUserIdleDisplaySleep", code: result)
        }
        displayAssertionID = assertionID
        return assertionID
    }

    private func releaseDisplayAssertion() {
        if let id = displayAssertionID {
            IOPMAssertionRelease(id)
            displayAssertionID = nil
        }
    }

    private func releaseSystemAssertion() {
        if let id = systemAssertionID {
            IOPMAssertionRelease(id)
            systemAssertionID = nil
        }
    }

    private func releaseAll() {
        releaseDisplayAssertion()
        releaseSystemAssertion()
        activeInfo = .none
    }
}
