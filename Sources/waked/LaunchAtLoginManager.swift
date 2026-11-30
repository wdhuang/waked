import Foundation
import ServiceManagement

enum LaunchAtLoginError: LocalizedError {
    case notAppBundle

    var errorDescription: String? {
        switch self {
        case .notAppBundle:
            return "Run waked.app (e.g. from /Applications) to enable Launch at Login."
        }
    }
}

final class LaunchAtLoginManager {
    var isAvailable: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    var isEnabled: Bool {
        guard isAvailable else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    func setEnabled(_ enabled: Bool) throws {
        guard isAvailable else {
            throw LaunchAtLoginError.notAppBundle
        }
        if enabled {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
        } else {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
        }
    }
}
