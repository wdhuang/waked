import Foundation

public enum WakedStatusFormatter {
    public static func primaryStatusLine(
        state: WakedOperationalState,
        snapshot: SystemSnapshot
    ) -> String {
        let prefix: String
        switch state {
        case .activeOnAC:
            prefix = "● Active"
        case .standbyOnBattery:
            prefix = "○ Standby"
        case .disabled:
            prefix = "○ Off"
        case .error(let message):
            prefix = "⚠︎ Error: \(message)"
        }

        var parts: [String] = [prefix]

        switch snapshot.powerSource {
        case .ac(let wattage):
            if let wattage, wattage > 0 {
                parts.append("AC \(wattage)W")
            } else {
                parts.append("AC")
            }
        case .battery(let percent):
            if let percent {
                parts.append("Battery \(percent)%")
            } else {
                parts.append("Battery")
            }
        case .unknown:
            parts.append("Power ?")
        }

        parts.append(snapshot.isLidClosed ? "Closed" : "Open")
        if snapshot.hasExternalDisplay {
            parts.append("Ext Display")
        } else if snapshot.isLidClosed {
            parts.append("No Display")
        }
        return parts.joined(separator: " · ")
    }

    public static func detailStatusLine(
        state: WakedOperationalState,
        now: Date = Date()
    ) -> String? {
        switch state {
        case .activeOnAC(let since, let expiresAt, let assertion):
            let elapsed = max(0, Int(now.timeIntervalSince(since)))
            var segments = ["Up \(formatHMS(elapsed))"]
            if let expiresAt {
                let remaining = max(0, Int(expiresAt.timeIntervalSince(now)))
                segments.append("\(formatHMS(remaining)) left")
            }
            segments.append(assertion.mode.descriptionText)
            return segments.joined(separator: " · ")
        case .standbyOnBattery:
            return "Resumes on AC power"
        case .disabled, .error:
            return nil
        }
    }

    public static func durationMenuTitle(
        state: WakedOperationalState,
        selectedDuration: WakeDuration,
        now: Date = Date()
    ) -> String {
        if case .activeOnAC(_, let expiresAt?, _) = state {
            let remaining = max(0, Int(expiresAt.timeIntervalSince(now)))
            return "Duration: \(formatHMS(remaining)) left"
        }
        return "Duration: \(selectedDuration.title)"
    }

    public static func tooltip(
        state: WakedOperationalState,
        snapshot: SystemSnapshot
    ) -> String {
        "waked — \(primaryStatusLine(state: state, snapshot: snapshot))"
    }

    public static func formatHMS(_ totalSeconds: Int) -> String {
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }
}
