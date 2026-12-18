import Foundation

/// Ending a test run with its result: how many tests ran, and where each failure is.
extension RunCommand {
    /// Report the results xcodebuild left in `bundle`; `failureCode` is nil when it succeeded.
    /// Throws if it succeeded without running a test.
    static func reportTests(in bundle: ResultBundle, failureCode: Int32?) async throws {
        // Without a bundle there was no test run: wrong arguments, or a query such as -showdestinations.
        guard bundle.exists else { return }

        switch await TestOutcome(failureCode: failureCode, results: bundle.read()) {
        case .passed(let results):
            announce("\n✓ \(results.counts)")
            bundle.deleteIfTemporary()
        case .failed(let results):
            let lines = ["", "✗ \(results.counts)"] + results.failureLines + ["Results: \(bundle.path)"]
            announce(lines.joined(separator: "\n"))
        case .noTestsRan:
            bundle.deleteIfTemporary()
            throw XCError.noTestsRan(filtered: bundle.arguments.contains { $0.hasPrefix("-only-testing") })
        case .failedBeforeTests:
            break // The bundle stays: xcodebuild's output names it.
        case .unreadable:
            announce("warning: couldn't read the test results in \(bundle.path)")
        }
    }
}
