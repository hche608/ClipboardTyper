import Cocoa
import OSLog

enum TypingStop: Error {
    case cancelled, focus, modifiers, failed, invalid
}

struct TypingResult: Equatable {
    let sent: Int
    let skipped: Int
    let remaining: Int
    let stop: TypingStop?
}

final class TypingEngine {
    typealias SendKeys = ([CGKeyCode], Bool) throws -> Void
    private let send: SendKeys
    private let wait: (UInt32) -> Void
    private let notify: (String) -> Void
    private let modifiersHeld: () -> Bool
    private let targetIsCurrent: () -> Bool
    private let onFinish: ((TypingResult) -> Void)?
    private let lock = NSLock()
    private var running = false
    private var stop: TypingStop?

    init(send: @escaping SendKeys = TypingEngine.systemSend,
         wait: @escaping (UInt32) -> Void = { usleep($0) },
         notify: @escaping (String) -> Void = { sendNotification(title: L10n.appName, body: $0) },
         modifiersHeld: @escaping () -> Bool = { false },
         targetIsCurrent: @escaping () -> Bool = { true },
         onFinish: ((TypingResult) -> Void)? = nil) {
        self.send = send
        self.wait = wait
        self.notify = notify
        self.modifiersHeld = modifiersHeld
        self.targetIsCurrent = targetIsCurrent
        self.onFinish = onFinish
    }

    var isRunning: Bool { lock.withLock { running } }

    func cancel(_ reason: TypingStop = .cancelled) {
        lock.withLock {
            if running && stop == nil { stop = reason }
        }
    }

    // Reserve before dispatch so an immediate cancel or second hotkey cannot race startup.
    func perform(config: AppConfig, text: String?, queue: DispatchQueue? = nil) {
        let acquired = lock.withLock {
            guard !running else { return false }
            running = true
            stop = nil
            return true
        }
        guard acquired else { return notify(L10n.alreadyTyping) }
        guard let queue else { return run(config, text) }
        queue.async { self.run(config, text) }
    }

    private func run(_ config: AppConfig, _ text: String?) {
        let result: TypingResult
        if let text, !text.isEmpty {
            let total = text.count
            var batch = Batch(config: config, total: total)
            do {
                guard config.chunkSize > 0, config.batchSize > 0 else { throw TypingStop.invalid }
                notify(L10n.typingStarted(total))
                try waitForRelease()
                for char in text {
                    try checkCancellation()
                    try batch.append(char, using: self)
                }
                try batch.flush(using: self)
                notify(batch.skipped == 0 ? L10n.typingDone(batch.sent)
                                          : L10n.typingDoneWithSkipped(batch.sent, batch.skipped))
                result = TypingResult(sent: batch.sent, skipped: batch.skipped, remaining: 0, stop: nil)
            } catch {
                let reason = error as? TypingStop ?? .failed
                let remaining = total - batch.sent - batch.skipped
                Logger.typing.notice("Stopped: \(String(describing: reason)), submitted \(batch.sent)")
                notify(L10n.stopped(reason, batch.sent, batch.skipped, remaining))
                result = TypingResult(sent: batch.sent, skipped: batch.skipped, remaining: remaining, stop: reason)
            }
        } else {
            notify(L10n.clipboardEmpty)
            result = TypingResult(sent: 0, skipped: 0, remaining: 0, stop: nil)
        }
        lock.withLock { running = false }
        onFinish?(result)
    }

    private func checkCancellation() throws {
        if let reason = lock.withLock({ stop }) { throw reason }
    }

    private func pause(_ duration: UInt32) throws {
        var remaining = duration
        while remaining > 0 {
            try checkCancellation()
            let slice = min(remaining, 50_000)
            wait(slice)
            remaining -= slice
        }
    }

    private func waitForRelease() throws {
        try pause(300_000)
        for _ in 0..<135 {
            if !modifiersHeld() { return }
            try pause(20_000)
        }
        if modifiersHeld() { throw TypingStop.modifiers }
    }

    private func submit(_ codes: [CGKeyCode], shift: Bool) throws {
        guard targetIsCurrent() else { throw TypingStop.focus }
        try checkCancellation()
        guard !modifiersHeld() else { throw TypingStop.modifiers }
        try send(codes, shift)
    }

    private static func systemSend(_ codes: [CGKeyCode], shift: Bool) throws {
        try autoreleasepool {
            let list = codes.map(String.init).joined(separator: ", ")
            let argument = codes.count == 1 ? list : "{\(list)}"
            let suffix = shift ? " using {shift down}" : ""
            let source = "tell application \"System Events\" to key code \(argument)\(suffix)"
            guard let script = NSAppleScript(source: source) else { throw TypingStop.failed }
            var error: NSDictionary?
            script.executeAndReturnError(&error)
            if let error {
                let code = error[NSAppleScript.errorNumber] as? Int ?? 0
                Logger.typing.error("System Events AppleScript error: \(code)")
                throw TypingStop.failed
            }
        }
    }

    private struct Batch {
        let config: AppConfig
        let total: Int
        var codes: [CGKeyCode] = []
        var shift: Bool?
        var sent = 0
        var skipped = 0
        var processed = 0

        mutating func append(_ char: Character, using engine: TypingEngine) throws {
            switch char {
            case "\r\n", "\n", "\r", "\t":
                try flush(using: engine)
                try transition(to: false, using: engine)
                try engine.submit([char == "\t" ? 48 : 36], shift: false)
                sent += 1
                if sent + skipped < total { try engine.pause(config.interKeyDelay) }
            default:
                try appendMapped(char, using: engine)
            }
            processed += 1
            if processed < total, processed.isMultiple(of: config.chunkSize) {
                try flush(using: engine)
                try engine.pause(config.interChunkDelay)
            }
        }

        mutating func appendMapped(_ char: Character, using engine: TypingEngine) throws {
            guard let (key, shifted) = charToKeyCode(char) else {
                skipped += 1
                return
            }
            try transition(to: shifted, using: engine)
            codes.append(key)
            if codes.count >= config.batchSize { try flush(using: engine) }
        }

        mutating func transition(to next: Bool, using engine: TypingEngine) throws {
            if let shift, shift != next {
                try flush(using: engine)
                try engine.pause(config.shiftToggleDelay)
            }
            shift = next
        }

        mutating func flush(using engine: TypingEngine) throws {
            guard !codes.isEmpty else { return }
            try engine.submit(codes, shift: shift ?? false)
            sent += codes.count
            codes.removeAll(keepingCapacity: true)
            // Keep the last Shift state even across full batches and chunks.
            if sent + skipped < total { try engine.pause(config.interKeyDelay) }
        }
    }
}
