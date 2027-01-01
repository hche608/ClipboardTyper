import Foundation
import OSLog
import Security

// Ad-hoc signed builds get a new cdhash identity every build, leaving stale TCC
// records that no longer match. Resetting both required permissions once per
// new build lets the existing permission flow prompt cleanly again.
struct StalePermissionCleanup {
    typealias FingerprintProvider = () -> String?
    typealias CommandRunner = ([String]) -> Int32

    static let fingerprintKey = "lastRunBuildFingerprint"
    static let defaultBundleID = "com.hche608.ClipboardTyper"

    private let defaults: UserDefaults
    private let bundleID: String
    private let fingerprint: FingerprintProvider
    private let runCommand: CommandRunner

    init(
        defaults: UserDefaults = .standard,
        bundleID: String = Bundle.main.bundleIdentifier ?? StalePermissionCleanup.defaultBundleID,
        fingerprint: @escaping FingerprintProvider = StalePermissionCleanup.currentFingerprint,
        runCommand: @escaping CommandRunner = StalePermissionCleanup.runCommand
    ) {
        self.defaults = defaults
        self.bundleID = bundleID
        self.fingerprint = fingerprint
        self.runCommand = runCommand
    }

    /// Returns true when a stale-permission reset was attempted for a new build.
    @discardableResult
    func runIfBuildChanged() -> Bool {
        guard let current = fingerprint() else { return false }
        // A missing fingerprint means upgrade from an older build that never
        // stored one; reset once so lingering stale TCC records are cleared.
        if defaults.string(forKey: Self.fingerprintKey) == current { return false }

        // Both services are reset even if the first fails. The fingerprint is
        // stored regardless of exit status so a failing tccutil cannot cause a
        // reset loop on every launch.
        for service in ["AppleEvents", "Accessibility"] {
            let status = runCommand(["/usr/bin/tccutil", "reset", service, bundleID])
            if status != 0 {
                Logger.app.error("tccutil reset \(service, privacy: .public) failed with status \(status)")
            }
        }
        defaults.set(current, forKey: Self.fingerprintKey)
        return true
    }

    static func currentFingerprint() -> String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var info: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(staticCode, flags, &info) == errSecSuccess,
              let dict = info as? [String: Any],
              let unique = dict[kSecCodeInfoUnique as String] as? Data,
              !unique.isEmpty else { return nil }
        return unique.map { String(format: "%02x", $0) }.joined()
    }

    private static func runCommand(_ arguments: [String]) -> Int32 {
        guard let executable = arguments.first else { return -1 }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = Array(arguments.dropFirst())
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            Logger.app.error("Failed to run \(executable, privacy: .public): \(error.localizedDescription)")
            return -1
        }
        process.waitUntilExit()
        return process.terminationStatus
    }
}
