import Foundation
import XCTest

/// Repository rules that used to live as prose in CLAUDE.md, checked against the source text.
/// Each failure message carries the reason for its rule. Change a rule only on purpose,
/// never just to get a red test green.
final class ConstraintTests: XCTestCase {
    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // WakedCoreTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // repo root

    /// The only IOPM assertion types waked may create.
    private static let allowedAssertionTypes: Set<String> = ["PreventSystemSleep", "PreventUserIdleDisplaySleep"]

    /// Files allowed to construct timers, with the exact number they construct.
    private static let timerAllowance: [String: Int] = [
        // 1 s refresh that runs only while the menu is open + one-shot duration expiry.
        "Sources/waked/StatusBarController.swift": 2,
    ]

    func testCoreImportsOnlyFoundation() throws {
        for file in try sources(in: "Sources/WakedCore", extension: "swift") {
            for module in matches(of: #"(?m)^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|package|internal|fileprivate|private)\s+)?import\s+(?:(?:class|struct|enum|protocol|func|var|let|typealias)\s+)?(\w+)"#, in: file.text)
            where module != "Foundation" {
                XCTFail("\(file.path) imports \(module). WakedCore depends only on Foundation so the state machine stays unit-testable; put AppKit/IOKit code in Sources/waked behind a protocol such as AssertionControlling.")
            }
        }
    }

    func testNoRootOrGlobalPowerSettings() throws {
        let banned: [(pattern: String, what: String)] = [
            (#"\bsudo\b"#, "sudo"),
            (#"disablesleep|SleepDisabled"#, "pmset disablesleep"),
            (#"with administrator privileges"#, "AppleScript admin privileges"),
            (#"\bSMJobBless\b|\bAuthorization(ExecuteWithPrivileges|Create)\b|\bdaemon\s*\(\s*plistName"#, "privileged helper / authorization"),
            (#"\bIOPMSet(SystemPowerSetting|PMPreferences|Aggressiveness)\b|\bIORegistryEntrySet\w*Propert"#, "system-wide power setting"),
            (#"\bProcess\s*\(|\bProcess\.run\b|\bNSTask\b|\bposix_spawn|(?<![.\w])system\s*\("#, "spawning a process"),
        ]
        let files = try sources(in: "Sources", extension: "swift") + sources(in: "scripts", extension: "sh")
        for file in files {
            for rule in banned where !matches(of: "(\(rule.pattern))", in: file.text).isEmpty {
                XCTFail("\(file.path) uses \(rule.what). waked must run without root and never change system-wide power settings (pmset disablesleep outlives a crash and can cook a closed laptop in a bag). Sleep control stays limited to per-process IOPM assertions, which the OS drops when waked exits.")
            }
        }
    }

    func testOnlySystemAndDisplaySleepAssertions() throws {
        let why = "waked holds only PreventSystemSleep (the assertion that keeps a closed lid awake on AC) and optionally PreventUserIdleDisplaySleep, both created in SleepAssertionManager and released on battery by WakedStateMachine."
        var typesUsed: Set<String> = []
        for file in try sources(in: "Sources", extension: "swift") {
            for api in matches(of: #"(\bIOPMAssertion(?:Create|Declare)\w*|\bbeginActivity\b|\bperformActivity\b)"#, in: file.text) {
                if api != "IOPMAssertionCreateWithName" || file.path != "Sources/waked/SleepAssertionManager.swift" {
                    XCTFail("\(file.path) calls \(api). \(why)")
                }
            }
            let calls = matches(of: #"(\bIOPMAssertionCreateWithName\s*\()"#, in: file.text).count
            let literalTypes = matches(of: #"\bIOPMAssertionCreateWithName\s*\(\s*"([^"]*)""#, in: file.text)
            if literalTypes.count != calls {
                XCTFail("\(file.path): pass the assertion type to IOPMAssertionCreateWithName as a string literal so this test can check it.")
            }
            for type in literalTypes where !Self.allowedAssertionTypes.contains(type) {
                XCTFail("\(file.path) creates a \(type) assertion. \(why)")
            }
            typesUsed.formUnion(literalTypes)
        }
        XCTAssertEqual(typesUsed, Self.allowedAssertionTypes, "Expected to find both allowed assertion types in Sources; if assertion creation moved or changed shape, update this test so it still sees it.")
    }

    func testNoPollingTimers() throws {
        let timerPattern = #"(\bTimer\s*\(|\bTimer\.init\s*\(|\bCFRunLoopTimerCreate\w*|\bafterDelay\s*:|\bscheduledTimer\s*\(|\bTimer\.publish\b|\bmakeTimerSource\b|\basyncAfter\s*\(|\bThread\.sleep\b|\busleep\s*\(|\bsleep\s*\()"#
        var seen: Set<String> = []
        for file in try sources(in: "Sources", extension: "swift") {
            let count = matches(of: timerPattern, in: file.text).count
            let allowed = Self.timerAllowance[file.path] ?? 0
            if count != allowed {
                XCTFail("\(file.path) constructs \(count) timer(s); allowed: \(allowed). Power, lid and display state come from the IOKit/CoreGraphics callbacks in PowerMonitor, never from polling. The only timers are StatusBarController's open-menu refresh and one-shot duration expiry. If you removed a timer, lower timerAllowance; don't raise it to add polling.")
            }
            seen.insert(file.path)
        }
        for path in Self.timerAllowance.keys where !seen.contains(path) {
            XCTFail("timerAllowance lists \(path), which no longer exists; remove it.")
        }
    }

    // MARK: - Helpers

    private struct SourceFile {
        let path: String
        let text: String
    }

    /// Files under `relativeDir` with the given extension, comments stripped (`//`, `/* */` or `#`).
    private func sources(in relativeDir: String, extension ext: String) throws -> [SourceFile] {
        let root = Self.repoRoot.standardizedFileURL.path
        let dir = Self.repoRoot.appendingPathComponent(relativeDir)
        guard let enumerator = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil) else {
            XCTFail("Cannot read \(dir.path)")
            return []
        }
        var files: [SourceFile] = []
        for case let url as URL in enumerator where url.pathExtension == ext {
            let raw = try String(contentsOf: url, encoding: .utf8)
            let commentPattern = ext == "swift" ? #"(?m)(^|\s)//.*$"# : #"(?m)(^|\s)#(?!!).*$"#
            let uncommented = ext == "swift" ? raw.replacingOccurrences(of: #"(?s)/\*.*?\*/"#, with: " ", options: .regularExpression) : raw
            let text = uncommented.replacingOccurrences(of: commentPattern, with: "$1", options: .regularExpression)
            files.append(SourceFile(path: String(url.standardizedFileURL.path.dropFirst(root.count + 1)), text: text))
        }
        XCTAssertFalse(files.isEmpty, "No .\(ext) files under \(relativeDir); did the repo layout change?")
        return files.sorted { $0.path < $1.path }
    }

    /// First capture group of every match.
    private func matches(of pattern: String, in text: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: pattern)
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        }
    }
}
