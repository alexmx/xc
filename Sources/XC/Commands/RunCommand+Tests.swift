import Foundation

/// Ending a test run with its result: how many tests ran, and where each failure is.
extension RunCommand {
    /// Run `xcodebuild`, then report the results it left in `bundle`. Throws if it failed, or
    /// if it succeeded without running a test.
    func reportTests(in bundle: ResultBundle, of xcodebuild: () async throws -> Void) async throws {
        var failure: XCError?
        var failureCode: Int32?
        do {
            try await xcodebuild()
        } catch XCError.buildFailed(let code) {
            failure = .buildFailed(code)
            failureCode = code
        }

        // Without a bundle there was no test run: wrong arguments, or a query such as -showdestinations.
        if bundle.exists {
            switch await TestOutcome(failureCode: failureCode, results: bundle.read()) {
            case .passed(let results):
                Self.announce("\n✓ \(results.counts)")
                bundle.deleteIfTemporary()
            case .failed(let results):
                let lines = ["", "✗ \(results.counts)"] + results.failureLines + ["Results: \(bundle.path)"]
                Self.announce(lines.joined(separator: "\n"))
            case .noTestsRan:
                bundle.deleteIfTemporary()
                let filtered = bundle.arguments.contains { $0.hasPrefix("-only-testing") }
                failure = .noTestsRan(filtered: filtered)
            case .failedBeforeTests:
                break // The bundle stays: xcodebuild's output names it.
            case .unreadable:
                Self.announce("warning: couldn't read the test results in \(bundle.path)")
            }
        }

        if let failure {
            throw failure
        }
    }
}
