import Cocoa
import Testing
@testable import ClipboardTyper

@Test func invalidConfigurationIsRejected() throws {
    var config = AppConfig.defaultConfig
    for field in [\AppConfig.chunkSize, \AppConfig.batchSize] {
        config = .defaultConfig
        config[keyPath: field] = 0
        let data = try JSONEncoder().encode(config)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(AppConfig.self, from: data) }
    }
    config = .defaultConfig
    config.keyCode = 65536
    let data = try JSONEncoder().encode(config)
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(AppConfig.self, from: data) }
}

@Test func legacyConfiguration() throws {
    let original = try JSONEncoder().encode(AppConfig.defaultConfig)
    var json = try #require(JSONSerialization.jsonObject(with: original) as? [String: Any])
    json.removeValue(forKey: "shiftToggleDelay")
    json["chunkSize"] = 1000
    let data = try JSONSerialization.data(withJSONObject: json)
    let config = try JSONDecoder().decode(AppConfig.self, from: data)
    #expect(config.shiftToggleDelay == 30000)
    #expect(config.chunkSize == 1000)
}

@Test func debugExpiresEvenWhenPaused() {
    let start = ContinuousClock.now
    let session = DebugSession(start: start)
    #expect(session.remaining(at: start) == 300)
    #expect(session.remaining(at: start + .milliseconds(299999)) == 1)
    #expect(session.remaining(at: start + .seconds(300)) == 0)
    #expect(session.remaining(at: start + .seconds(600)) == 0)
}

@Test func hotkeyFiltering() {
    #expect(HotKeyConfig.record(53, []) == .cancel)
    #expect(HotKeyConfig.record(9, [.capsLock]) == .ignore)
    #expect(HotKeyConfig.record(114, []) == .ignore)
    #expect(HotKeyConfig.record(64, [.function]) == .key(HotKeyConfig(keyCode: 64)))
    #expect(HotKeyConfig.record(9, [.option, .control]) == .key(HotKeyConfig(keyCode: 9, control: true, option: true)))
}

@Test func configAndLoginPersistence() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let file = root.appendingPathComponent("config.json")
    #expect(try loadConfig(from: file).keyCode == 9)
    try saveConfig(.defaultConfig, to: file)
    defer { do { try FileManager.default.removeItem(at: root) } catch { Issue.record(error) } }
    #expect(try loadConfig(from: file).batchSize == 10)
    #expect(throws: Error.self) { try saveConfig(.defaultConfig, to: root) }
    try Data("invalid".utf8).write(to: file)
    #expect(throws: Error.self) { try loadConfig(from: file) }
    #expect(try Data(contentsOf: file) == Data("invalid".utf8))
    var registered = 0
    var unregistered = 0
    #expect(throws: Error.self) {
        try setLaunchAtLogin(
            true,
            status: { .notRegistered },
            register: { throw CocoaError(.fileWriteUnknown) },
            unregister: { unregistered += 1 }
        )
    }
    try setLaunchAtLogin(true, status: { .notRegistered },
                         register: { registered += 1 }, unregister: { unregistered += 1 })
    #expect(registered == 1 && unregistered == 0)

    try setLaunchAtLogin(true, status: { .enabled },
                         register: { registered += 1 }, unregister: { unregistered += 1 })
    #expect(registered == 1)

    try setLaunchAtLogin(false, status: { .notRegistered },
                         register: { registered += 1 }, unregister: { unregistered += 1 })
    #expect(unregistered == 0)

    try setLaunchAtLogin(false, status: { .enabled },
                         register: { registered += 1 }, unregister: { unregistered += 1 })
    #expect(unregistered == 1)
}

@Test func rejectedHotkeyRestoresPrevious() {
    var candidate = AppConfig.defaultConfig
    candidate.keyCode = 10
    var attempts: [UInt32] = []
    var saved = false
    #expect(throws: Error.self) {
        try changeBinding(from: .defaultConfig, to: candidate, register: { config in
            attempts.append(config.keyCode)
            if config.keyCode == 10 { throw CocoaError(.fileWriteUnknown) }
        }, save: { _ in saved = true })
    }
    #expect(attempts == [10, 9])
    #expect(saved == false)
}

@Test @MainActor func speedSavePreservesLegacySettings() {
    _ = NSApplication.shared
    var config = AppConfig.defaultConfig
    config.chunkSize = 1000
    var saved: AppConfig?
    let window = SpeedSettingsWindow(config: config) { saved = $0; return true }
    window.savePressed()
    #expect(saved?.chunkSize == 1000)
}

@Test @MainActor func debugWindowClosesAndReleasesBothMonitors() throws {
    _ = NSApplication.shared
    var now = ContinuousClock.now
    var registrations = 0
    var removals = 0
    let window = DebugWindow(now: { now }, observe: { _ in
        registrations += 1
        return { removals += 1 }
    })
    #expect(window.isMonitoring)
    #expect(window.title.contains("05:00"))
    now += .seconds(100)
    window.refreshDeadline()
    #expect(window.title.contains("03:20"))
    window.toggleMonitoring()
    #expect(removals == 1)
    #expect(window.title.contains("05:00"))
    now += .seconds(199)
    window.refreshDeadline()
    #expect(window.title.contains("05:00"))
    window.toggleMonitoring()
    #expect(window.title.contains("05:00"))
    #expect(registrations == 2)
    #expect(window.textView.string.isEmpty == false)
    now += .seconds(300)
    window.refreshDeadline()
    #expect(window.isMonitoring == false)
    #expect(window.contentView == nil)
    #expect(window.textView.string.isEmpty)
    #expect(removals == 2)
}

@Test func savingFailureRestoresPreviousBinding() {
    var candidate = AppConfig.defaultConfig
    candidate.keyCode = 10
    var attempts = [UInt32]()
    #expect(throws: Error.self) {
        try changeBinding(from: .defaultConfig, to: candidate, register: { attempts.append($0.keyCode) },
                          save: { _ in throw CocoaError(.fileWriteNoPermission) })
    }
    #expect(attempts == [10, 9])
}
