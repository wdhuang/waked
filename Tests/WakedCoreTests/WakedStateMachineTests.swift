import Foundation
import XCTest
@testable import WakedCore

private final class MockAssertionController: AssertionControlling {
    var activeInfo: ActiveAssertionInfo = .none
    var appliedModes: [AssertionMode] = []
    var shouldFail = false

    struct MockError: LocalizedError {
        var errorDescription: String? { "IOPMAssertion failed" }
    }

    func apply(mode: AssertionMode) -> Result<ActiveAssertionInfo, Error> {
        appliedModes.append(mode)
        if shouldFail, mode != .none {
            activeInfo = .none
            return .failure(MockError())
        }
        switch mode {
        case .none:
            activeInfo = .none
        case .systemSleepOnly:
            activeInfo = ActiveAssertionInfo(mode: .systemSleepOnly, systemAssertionID: 101, displayAssertionID: nil)
        case .systemAndDisplaySleep:
            activeInfo = ActiveAssertionInfo(mode: .systemAndDisplaySleep, systemAssertionID: 101, displayAssertionID: 202)
        }
        return .success(activeInfo)
    }
}

final class WakedStateMachineTests: XCTestCase {
    func testActiveOnACAndStandbyOnBattery() {
        var currentTime = Date(timeIntervalSince1970: 1_000)
        let mock = MockAssertionController()
        let acSnapshot = SystemSnapshot(powerSource: .ac(wattage: 90), isLidClosed: true, hasExternalDisplay: false)
        let sm = WakedStateMachine(
            assertionController: mock,
            initialSnapshot: acSnapshot,
            isEnabled: true,
            allowDisplaySleep: true,
            now: { currentTime }
        )

        XCTAssertTrue(sm.state.isProtecting)
        XCTAssertEqual(mock.activeInfo.mode, .systemSleepOnly)

        // Unplug power -> must immediately release assertion and go standby
        currentTime = currentTime.addingTimeInterval(60)
        sm.updateSnapshot(SystemSnapshot(powerSource: .battery(percent: 98), isLidClosed: true, hasExternalDisplay: false))
        XCTAssertEqual(sm.state, .standbyOnBattery)
        XCTAssertEqual(mock.activeInfo.mode, .none)

        // Plug AC back in -> automatically restores PreventSystemSleep
        currentTime = currentTime.addingTimeInterval(120)
        sm.updateSnapshot(acSnapshot)
        if case .activeOnAC(let since, _, let info) = sm.state {
            XCTAssertEqual(since, currentTime)
            XCTAssertEqual(info.mode, .systemSleepOnly)
        } else {
            XCTFail("Expected activeOnAC after re-plugging AC")
        }
    }

    func testNonACPowerAlwaysReleasesAssertions() {
        let ac = SystemSnapshot(powerSource: .ac(wattage: 90), isLidClosed: true, hasExternalDisplay: false)
        for source in [PowerSource.battery(percent: 50), .battery(percent: nil), .unknown] {
            for allowDisplaySleep in [true, false] {
                for duration in WakeDuration.presets {
                    let context = "source=\(source) allowDisplaySleep=\(allowDisplaySleep) duration=\(duration.title): battery is out of scope for v1, so any non-AC source must hold no assertion (thermal safety in a closed bag)"
                    let offAC = SystemSnapshot(powerSource: source, isLidClosed: true, hasExternalDisplay: false)

                    // Unplugging while active.
                    let mock = MockAssertionController()
                    let sm = WakedStateMachine(
                        assertionController: mock,
                        initialSnapshot: ac,
                        isEnabled: true,
                        allowDisplaySleep: allowDisplaySleep,
                        selectedDuration: duration
                    )
                    XCTAssertTrue(sm.state.isProtecting, context)
                    sm.updateSnapshot(offAC)
                    XCTAssertEqual(sm.state, .standbyOnBattery, context)
                    XCTAssertEqual(mock.activeInfo.mode, .none, context)

                    // Every user action while off AC must keep assertions released.
                    mock.appliedModes.removeAll()
                    sm.setAllowDisplaySleep(!allowDisplaySleep)
                    sm.setDuration(duration)
                    sm.toggleEnabled()
                    sm.toggleEnabled()
                    sm.setEnabled(true)
                    sm.checkExpiration()
                    XCTAssertTrue(mock.appliedModes.allSatisfy { $0 == .none }, "\(context); applied \(mock.appliedModes)")
                    XCTAssertEqual(sm.state, .standbyOnBattery, context)

                    // Launching while already off AC.
                    let coldMock = MockAssertionController()
                    let coldStart = WakedStateMachine(
                        assertionController: coldMock,
                        initialSnapshot: offAC,
                        isEnabled: true,
                        allowDisplaySleep: allowDisplaySleep,
                        selectedDuration: duration
                    )
                    XCTAssertEqual(coldStart.state, .standbyOnBattery, context)
                    XCTAssertTrue(coldMock.appliedModes.allSatisfy { $0 == .none }, "\(context); applied \(coldMock.appliedModes)")
                }
            }
        }
    }

    func testToggleAllowDisplaySleepPreservesStartTime() {
        var currentTime = Date(timeIntervalSince1970: 2_000)
        let mock = MockAssertionController()
        let sm = WakedStateMachine(
            assertionController: mock,
            initialSnapshot: SystemSnapshot(powerSource: .ac(wattage: 65), isLidClosed: false, hasExternalDisplay: true),
            isEnabled: true,
            allowDisplaySleep: true,
            now: { currentTime }
        )

        let startTime = currentTime
        currentTime = currentTime.addingTimeInterval(300)
        sm.setAllowDisplaySleep(false)

        if case .activeOnAC(let since, _, let info) = sm.state {
            XCTAssertEqual(since, startTime)
            XCTAssertEqual(info.mode, .systemAndDisplaySleep)
        } else {
            XCTFail("Expected activeOnAC")
        }
    }

    func testTimedDurationAutoDisablesOnExpiration() {
        var currentTime = Date(timeIntervalSince1970: 5_000)
        let mock = MockAssertionController()
        let sm = WakedStateMachine(
            assertionController: mock,
            initialSnapshot: SystemSnapshot(powerSource: .ac(wattage: 90), isLidClosed: true, hasExternalDisplay: false),
            isEnabled: false,
            allowDisplaySleep: true,
            now: { currentTime }
        )

        XCTAssertEqual(sm.state, .disabled)

        sm.setDuration(.minutes(30))
        XCTAssertTrue(sm.isEnabled)
        XCTAssertTrue(sm.state.isProtecting)

        currentTime = currentTime.addingTimeInterval(29 * 60)
        sm.checkExpiration()
        XCTAssertTrue(sm.isEnabled)
        XCTAssertTrue(sm.state.isProtecting)

        currentTime = currentTime.addingTimeInterval(60)
        sm.checkExpiration()
        XCTAssertFalse(sm.isEnabled)
        XCTAssertEqual(sm.selectedDuration, .indefinite)
        XCTAssertEqual(sm.state, .disabled)
        XCTAssertEqual(mock.activeInfo.mode, .none)
    }

    func testStatusFormatting() {
        let now = Date(timeIntervalSince1970: 10_000)
        let since = now.addingTimeInterval(-3665)
        let state = WakedOperationalState.activeOnAC(
            since: since,
            expiresAt: nil,
            assertion: ActiveAssertionInfo(mode: .systemSleepOnly, systemAssertionID: 1)
        )
        let snapshot = SystemSnapshot(powerSource: .ac(wattage: 90), isLidClosed: true, hasExternalDisplay: false)

        XCTAssertEqual(
            WakedStatusFormatter.primaryStatusLine(state: state, snapshot: snapshot),
            "● Active · AC 90W · Closed · No Display"
        )
        XCTAssertEqual(
            WakedStatusFormatter.detailStatusLine(state: state, now: now),
            "Up 01:01:05 · PreventSystemSleep"
        )

        let openBattery = SystemSnapshot(powerSource: .battery(percent: 82), isLidClosed: false, hasExternalDisplay: false)
        XCTAssertEqual(
            WakedStatusFormatter.primaryStatusLine(state: .standbyOnBattery, snapshot: openBattery),
            "○ Standby · Battery 82% · Open"
        )
        XCTAssertEqual(
            WakedStatusFormatter.detailStatusLine(state: .standbyOnBattery, now: now),
            "Resumes on AC power"
        )
        XCTAssertNil(WakedStatusFormatter.detailStatusLine(state: .disabled, now: now))

        let timedState = WakedOperationalState.activeOnAC(
            since: since,
            expiresAt: now.addingTimeInterval(125),
            assertion: ActiveAssertionInfo(mode: .systemSleepOnly, systemAssertionID: 1)
        )
        XCTAssertEqual(
            WakedStatusFormatter.durationMenuTitle(state: timedState, selectedDuration: .minutes(30), now: now),
            "Duration: 00:02:05 left"
        )
        XCTAssertEqual(
            WakedStatusFormatter.durationMenuTitle(state: state, selectedDuration: .indefinite, now: now),
            "Duration: Indefinite"
        )
    }
}
