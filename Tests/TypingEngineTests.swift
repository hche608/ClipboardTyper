import XCTest
import Foundation
@preconcurrency @testable import ClipboardTyper

final class TypingEngineTests: XCTestCase {
    private func checkEmpty(_ text: String?) {
        var messages = [String]()
        let engine = TypingEngine(
            send: { _, _ in XCTFail("Unexpected key") },
            wait: { _ in XCTFail("Unexpected wait") },
            notify: { messages.append($0) }
        )
        engine.perform(config: .defaultConfig, text: text)
        XCTAssertEqual(messages, [L10n.clipboardEmpty])
    }

    func testPerformNilTextDoesNotCrash() { checkEmpty(nil) }
    func testPerformEmptyTextDoesNotCrash() { checkEmpty("") }

    func testReentryGuardPreventsConccurrentExecution() {
        let sending = DispatchSemaphore(value: 0)
        let resume = DispatchSemaphore(value: 0)
        let done = expectation(description: "First perform completes")
        let rejected = expectation(description: "Second call rejected")
        let engine = TypingEngine(send: { codes, _ in
            XCTAssertEqual(codes, [0])
            sending.signal()
            XCTAssertEqual(resume.wait(timeout: .now() + 3), .success)
        }, wait: { _ in }, notify: { message in
            if message == L10n.alreadyTyping { rejected.fulfill() }
        })
        DispatchQueue.global().async {
            engine.perform(config: .defaultConfig, text: "a")
            done.fulfill()
        }
        XCTAssertEqual(sending.wait(timeout: .now() + 2), .success)
        engine.perform(config: .defaultConfig, text: "b")
        resume.signal()
        wait(for: [done, rejected], timeout: 10)
        XCTAssertFalse(engine.isRunning)
    }
}
