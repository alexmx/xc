import Foundation
import Testing
@testable import xc

/// Reading real `xcresulttool get test-results tests` output, saved in Fixtures
/// (Xcode 27.2, with device IDs and paths replaced).
@Suite("TestResults Tests")
struct TestResultsTests {
    private func results(_ fixture: String) throws -> TestResults {
        let url = try #require(Bundle.module.url(forResource: fixture, withExtension: "json", subdirectory: "Fixtures"))
        return try TestResults(json: Data(contentsOf: url))
    }

    /// A report of one test bundle with these test cases, for counts no fixture has.
    private func results(testCases: [String]) throws -> TestResults {
        let json = """
        {"testNodes": [{"nodeType": "Unit test bundle", "name": "AppTests", "children": [
        \(testCases.joined(separator: ","))
        ]}]}
        """
        return try TestResults(json: Data(json.utf8))
    }

    private func testCase(_ result: String) -> String {
        #"{"nodeType": "Test Case", "name": "t()", "nodeIdentifier": "t()", "result": "\#(result)"}"#
    }

    @Test("every failed expectation is listed with its test, argument, file and line")
    func failures() throws {
        let results = try results("failures")
        #expect(results.counts == "5 failed, 1 passed, 1 skipped, 1 expected failure")
        #expect(results.total == 8)
        #expect(results.failureLines == [
            "DemoTests/two() \"two failures\"",
            "  t.swift:4: Expectation failed: 1 == 2",
            "  t.swift:4: Expectation failed: \"a\" == \"b\": custom note",
            "DemoTests/param(n:) with 2",
            "  t.swift:5: Expectation failed: n == 1",
            "    n → 2",
            "DemoTests/param(n:) with 3",
            "  t.swift:5: Expectation failed: n == 1",
            "    n → 3",
            "DemoTests/X/testA()",
            "  t.swift:10: XCTAssertEqual failed: (\"1\") is not equal to (\"2\") - xct",
            "  t.swift:10: XCTAssertTrue failed",
            "DemoTests/S/thrown()",
            "  t.swift:9: Caught error: CancellationError()",
            "DemoTests/S/viaHelper()",
            "  t.swift:9: Expectation failed: Bool(false)",
            "    false → ()"
        ])
    }

    @Test("with two destinations a test counts once, and its failures name the devices")
    func twoDestinations() throws {
        let results = try results("two-destinations")
        #expect(results.counts == "3 failed, 1 passed, 1 skipped")
        let both = "on iPad Pro 13-inch (M5) and iPhone 17"
        let lines = results.failureLines
        #expect(lines.prefix(6) == [
            "DemoTests/twoFailures() \"has two failures\"",
            "  DemoTests.swift:6 \(both): Expectation failed: 1 == 2",
            "  DemoTests.swift:7 \(both): Expectation failed: \"a\" == \"b\": custom note",
            "DemoTests/parameterized(n:) with 2",
            "  DemoTests.swift:11 \(both): Expectation failed: n == 1",
            "    n → 2"
        ])
        #expect(lines.contains { $0.hasPrefix("  DemoTests.swift:15 on iPad Pro 13-inch (M5): Expectation failed:") })
    }

    @Test("a test that passed on retry counts as passed, without its earlier failures")
    func passedOnRetry() throws {
        let results = try results("passed-on-retry")
        #expect(results.counts == "1 passed")
        #expect(results.failures.isEmpty)
    }

    @Test("a crash has no file or line")
    func crash() throws {
        let results = try results("crash")
        let message = "  Crash: xctest at specialized static Runner._applyScopingTraits(for:testCase:_:)"
        #expect(results.counts == "2 failed")
        #expect(results.failureLines == ["DemoTests/ok()", message, "DemoTests/crash()", message])
    }

    @Test("the same failure repeated in a run is listed once, with how often it happened")
    func repeatedFailure() throws {
        func message(_ text: String) -> String {
            let location = #"{"filePath": "/work/T.swift", "lineNumber": 3}"#
            return #"{"nodeType": "Failure Message", "name": "\#(text)", "sourceLocation": \#(location)}"#
        }
        func failed(_ type: String, _ name: String, _ children: [String]) -> String {
            let list = children.joined(separator: ",")
            return #"{"nodeType": "\#(type)", "name": "\#(name)", "result": "Failed", "children": [\#(list)]}"#
        }
        let same = message("same")

        let oneDevice = failed("Test Case", "t()", [same, same, message("other"), same])
        #expect(try results(testCases: [oneDevice]).failureLines == [
            "AppTests/t()",
            "  T.swift:3 (3 times): same",
            "  T.swift:3: other"
        ])

        let twoDevices = failed("Test Case", "t()", [
            failed("Device", "iPad", [same, same]),
            failed("Device", "iPhone", [same])
        ])
        #expect(try results(testCases: [twoDevices]).failureLines == [
            "AppTests/t()",
            "  T.swift:3 on iPad (2 times) and iPhone: same"
        ])
    }

    @Test("a failed test without a message is still listed")
    func failureWithoutMessage() throws {
        #expect(try results(testCases: [testCase("Failed")]).failureLines == ["AppTests/t()"])
    }

    @Test("a run that matched no tests has none")
    func noTests() throws {
        #expect(try results("no-tests").total == 0)
    }

    @Test("counts group thousands, whatever the locale, and leave out zeros")
    func counts() throws {
        let passing = Array(repeating: testCase("Passed"), count: 1556)
        let skipped = [testCase("Skipped"), testCase("Skipped")]
        #expect(try results(testCases: passing + skipped).counts == "1,556 passed, 2 skipped")
        #expect(try results(testCases: skipped).counts == "0 passed, 2 skipped")
        #expect(try results(testCases: [testCase("unknown")]).counts == "0 passed, 1 without a result")
    }

    @Test("output that isn't a test report can't be read")
    func unreadable() {
        #expect(throws: DecodingError.self) { try TestResults(json: Data("{}".utf8)) }
    }

    // MARK: - Outcome

    @Test("no tests is a failure only when xcodebuild succeeded")
    func outcomeWithoutTests() throws {
        let none = try results("no-tests")
        #expect(TestOutcome(failureCode: nil, results: none) == .noTestsRan)
        #expect(TestOutcome(failureCode: 65, results: none) == .failedBeforeTests)
    }

    @Test("xcodebuild's exit code decides whether the run passed")
    func outcomeWithTests() throws {
        let passing = try results("passed-on-retry")
        let failing = try results("failures")
        #expect(TestOutcome(failureCode: nil, results: passing) == .passed(passing))
        #expect(TestOutcome(failureCode: 65, results: failing) == .failed(failing))
        #expect(TestOutcome(failureCode: 65, results: passing) == .failed(passing))
    }

    @Test("unreadable results are neither passed nor failed", arguments: [nil, 65])
    func outcomeUnreadable(failureCode: Int32?) {
        #expect(TestOutcome(failureCode: failureCode, results: nil) == .unreadable)
    }
}
