import Foundation
import Testing
@testable import ClipboardTyper

private final class Trace {
    var keys = [String]()
    var delays = [UInt32]()
    var messages = [String]()
    var failAt: Int?
    var foreground = true
    var held = false
    var afterSend: (() -> Void)?

    func engine() -> TypingEngine {
        TypingEngine(send: { codes, shift in
            if self.keys.count == self.failAt { throw CocoaError(.fileReadUnknown) }
            self.keys.append((shift ? "+" : "") + codes.description)
            self.afterSend?()
        }, wait: { self.delays.append($0) }, notify: { self.messages.append($0) },
        modifiersHeld: { self.held }, targetIsCurrent: { self.foreground })
    }
}

@Test func windowsLinesAndTabs() {
    let trace = Trace()
    trace.engine().perform(config: .defaultConfig, text: "A\r\nB\tc\rd\n")
    #expect(trace.keys == ["+[0]", "[36]", "+[11]", "[48]", "[8]", "[36]", "[2]", "[36]"])
}

@Test func batchTransitions() {
    for (batch, chunk) in [(1, 100), (10, 100), (20, 10)] {
        let trace = Trace()
        var config = AppConfig.defaultConfig
        config.batchSize = batch
        config.chunkSize = chunk
        trace.engine().perform(config: config, text: "aaaaaaaaaaB")
        #expect(trace.delays.filter { $0 == 30000 }.count == 1)
        #expect(trace.keys.last == "+[11]")
    }
}

@Test func skipsAreSeparate() {
    let trace = Trace()
    trace.engine().perform(config: .defaultConfig, text: "a中b")
    #expect(trace.keys == ["[0, 11]"])
    #expect(trace.messages.last == L10n.typingDoneWithSkipped(2, 1))
    trace.engine().perform(config: .defaultConfig, text: "中文")
    #expect(trace.messages.last == L10n.typingDoneWithSkipped(0, 2))
}

@Test func failureStopsBeforeRemainingKeys() {
    let trace = Trace()
    trace.failAt = 1
    trace.engine().perform(config: .defaultConfig, text: "a\nb")
    #expect(trace.keys == ["[0]"])
    #expect(trace.messages.last == L10n.stopped(.failed, 1, 0, 2))
}

@Test func interruptionBetweenBatches() {
    for reason in [TypingStop.cancelled, .focus] {
        let trace = Trace()
        let engine = trace.engine()
        trace.afterSend = {
            if reason == .cancelled { engine.cancel() } else { trace.foreground = false }
        }
        engine.perform(config: .defaultConfig, text: "a\nb")
        trace.afterSend = nil
        #expect(trace.keys == ["[0]"])
        #expect(trace.messages.last == L10n.stopped(reason, 1, 0, 2))
        #expect(engine.isRunning == false)
    }
}

@Test func heldKeysTimeOut() {
    let trace = Trace()
    trace.held = true
    trace.engine().perform(config: .defaultConfig, text: "a")
    #expect(trace.keys.isEmpty)
    #expect(trace.delays.reduce(0, +) == 3_000_000)
    #expect(trace.messages.last == L10n.stopped(.modifiers, 0, 0, 1))
}

@Test func heldModifierDuringTypingStopsNextBatch() {
    let trace = Trace()
    trace.afterSend = { [weak trace] in trace?.held = true }
    trace.engine().perform(config: .defaultConfig, text: "a\nb")
    #expect(trace.keys == ["[0]"])
    #expect(trace.messages.last == L10n.stopped(.modifiers, 1, 0, 2))
}

@Test func lastBatchHasNoTrailingWait() {
    let trace = Trace()
    var config = AppConfig.defaultConfig
    config.chunkSize = 1
    trace.engine().perform(config: config, text: "a")
    #expect(trace.delays.reduce(0, +) == 300_000)
}
