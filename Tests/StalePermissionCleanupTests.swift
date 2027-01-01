import Foundation
import Testing
@testable import ClipboardTyper

private func makeDefaults() -> (defaults: UserDefaults, suite: String) {
    let suite = "StalePermissionCleanupTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return (defaults, suite)
}

private let bundleID = "com.example.test"

@Test func firstLaunchResetsOnceAndStoresFingerprint() {
    let (defaults, suite) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }
    var commands: [[String]] = []
    let cleanup = StalePermissionCleanup(
        defaults: defaults,
        bundleID: bundleID,
        fingerprint: { "aaa" },
        runCommand: { commands.append($0); return 0 }
    )

    #expect(cleanup.runIfBuildChanged())
    #expect(commands == [
        ["/usr/bin/tccutil", "reset", "AppleEvents", bundleID],
        ["/usr/bin/tccutil", "reset", "Accessibility", bundleID],
    ])
    #expect(defaults.string(forKey: StalePermissionCleanup.fingerprintKey) == "aaa")

    var secondRunCommands: [[String]] = []
    let secondLaunch = StalePermissionCleanup(
        defaults: defaults,
        bundleID: bundleID,
        fingerprint: { "aaa" },
        runCommand: { secondRunCommands.append($0); return 0 }
    )
    #expect(!secondLaunch.runIfBuildChanged())
    #expect(secondRunCommands.isEmpty)
}

@Test func sameFingerprintDoesNothing() {
    let (defaults, suite) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set("aaa", forKey: StalePermissionCleanup.fingerprintKey)
    var commands: [[String]] = []
    let cleanup = StalePermissionCleanup(
        defaults: defaults,
        bundleID: bundleID,
        fingerprint: { "aaa" },
        runCommand: { commands.append($0); return 0 }
    )

    #expect(!cleanup.runIfBuildChanged())
    #expect(commands.isEmpty)
    #expect(defaults.string(forKey: StalePermissionCleanup.fingerprintKey) == "aaa")
}

@Test func changedFingerprintResetsBothServicesAndStoresNewFingerprint() {
    let (defaults, suite) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set("aaa", forKey: StalePermissionCleanup.fingerprintKey)
    var commands: [[String]] = []
    let cleanup = StalePermissionCleanup(
        defaults: defaults,
        bundleID: bundleID,
        fingerprint: { "bbb" },
        runCommand: { commands.append($0); return 0 }
    )

    #expect(cleanup.runIfBuildChanged())
    #expect(commands == [
        ["/usr/bin/tccutil", "reset", "AppleEvents", bundleID],
        ["/usr/bin/tccutil", "reset", "Accessibility", bundleID],
    ])
    #expect(defaults.string(forKey: StalePermissionCleanup.fingerprintKey) == "bbb")
}

@Test func resetFailureDoesNotRepeatOnNextLaunch() {
    let (defaults, suite) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set("aaa", forKey: StalePermissionCleanup.fingerprintKey)
    var commands: [[String]] = []
    let cleanup = StalePermissionCleanup(
        defaults: defaults,
        bundleID: bundleID,
        fingerprint: { "bbb" },
        runCommand: { commands.append($0); return 1 }
    )

    #expect(cleanup.runIfBuildChanged())
    #expect(commands.count == 2)
    #expect(defaults.string(forKey: StalePermissionCleanup.fingerprintKey) == "bbb")

    var secondRunCommands: [[String]] = []
    let nextLaunch = StalePermissionCleanup(
        defaults: defaults,
        bundleID: bundleID,
        fingerprint: { "bbb" },
        runCommand: { secondRunCommands.append($0); return 1 }
    )
    #expect(!nextLaunch.runIfBuildChanged())
    #expect(secondRunCommands.isEmpty)
}

@Test func unavailableFingerprintSkipsCleanup() {
    let (defaults, suite) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set("aaa", forKey: StalePermissionCleanup.fingerprintKey)
    var commands: [[String]] = []
    let cleanup = StalePermissionCleanup(
        defaults: defaults,
        bundleID: bundleID,
        fingerprint: { nil },
        runCommand: { commands.append($0); return 0 }
    )

    #expect(!cleanup.runIfBuildChanged())
    #expect(commands.isEmpty)
    #expect(defaults.string(forKey: StalePermissionCleanup.fingerprintKey) == "aaa")
}
