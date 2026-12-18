import Foundation

/// How many tests a run had and what failed, from `xcresulttool get test-results tests`.
/// A test counts once, however many destinations, arguments or repetitions it ran with.
struct TestResults: Equatable {
    struct FailedTest: Equatable {
        /// "Target/Suite/test()", as `-only-testing` takes it, then the display name and argument.
        let name: String
        var issues: [Issue] = []
    }

    struct Issue: Equatable {
        /// "File.swift:12"; nil for a crash.
        let location: String?
        let message: String
        var runs: [Run]
    }

    /// Where an issue happened, and how often: a loop or a repetition can repeat it.
    struct Run: Equatable {
        /// The device and test plan configuration; nil when there was only one.
        let name: String?
        var count = 1
    }

    private(set) var passed = 0
    private(set) var failed = 0
    private(set) var skipped = 0
    private(set) var expectedFailures = 0
    private(set) var unknown = 0
    private(set) var failures: [FailedTest] = []

    var total: Int {
        passed + failed + skipped + expectedFailures + unknown
    }

    init(json: Data) throws {
        for node in try JSONDecoder().decode(Report.self, from: json).testNodes {
            add(node, target: nil)
        }
    }

    // MARK: - Reading the tree

    private struct Report: Decodable {
        let testNodes: [Node]
    }

    private struct Node: Decodable {
        struct Location: Decodable {
            let filePath: String
            let lineNumber: Int
        }

        let nodeType: String
        let name: String
        let nodeIdentifier: String?
        let result: String?
        let sourceLocation: Location?
        let children: [Node]?
    }

    /// Count the test cases at and below `node`. `target` is the test bundle it's in.
    private mutating func add(_ node: Node, target: String?) {
        guard node.nodeType == "Test Case" else {
            let target = node.nodeType.hasSuffix("test bundle") ? node.name : target
            for child in node.children ?? [] {
                add(child, target: target)
            }
            return
        }

        switch node.result {
        case "Passed": passed += 1
        case "Skipped": skipped += 1
        case "Expected Failure": expectedFailures += 1
        case "Failed":
            failed += 1
            let name = Self.name(of: node, target: target)
            let known = failures.count
            addIssues(below: node, test: name, argument: nil, run: [])
            if failures.count == known {
                failures.append(FailedTest(name: name))
            }
        default: unknown += 1
        }
    }

    private static func name(of test: Node, target: String?) -> String {
        let identifier = test.nodeIdentifier ?? test.name
        let path = target.map { "\($0)/\(identifier)" } ?? identifier
        return identifier.hasSuffix(test.name) ? path : "\(path) \"\(test.name)\""
    }

    /// Collect the failure messages below `node`, leaving out the parts that passed: an argument,
    /// a device, or a device where the test passed on retry.
    private mutating func addIssues(below node: Node, test: String, argument: String?, run: [String]) {
        for child in node.children ?? [] where child.result == nil || child.result == "Failed" {
            switch child.nodeType {
            case "Failure Message":
                add(child, to: argument.map { "\(test) with \($0)" } ?? test, run: run)
            case "Arguments":
                addIssues(below: child, test: test, argument: child.name, run: run)
            case "Device", "Test Plan Configuration":
                addIssues(below: child, test: test, argument: argument, run: run + [child.name])
            default:
                addIssues(below: child, test: test, argument: argument, run: run)
            }
        }
    }

    /// Add one failure message, counting it with the same one from earlier.
    private mutating func add(_ message: Node, to test: String, run: [String]) {
        let index = failures.firstIndex { $0.name == test } ?? failures.endIndex
        if index == failures.endIndex {
            failures.append(FailedTest(name: test))
        }

        let location = message.sourceLocation.map {
            "\(($0.filePath as NSString).lastPathComponent):\($0.lineNumber)"
        }
        let runName = run.isEmpty ? nil : run.joined(separator: ", ")
        if let same = failures[index].issues.firstIndex(where: {
            $0.location == location && $0.message == message.name
        }) {
            failures[index].issues[same].addRun(named: runName)
        } else {
            failures[index].issues.append(Issue(location: location, message: message.name, runs: [Run(name: runName)]))
        }
    }
}

private extension TestResults.Issue {
    mutating func addRun(named name: String?) {
        if let index = runs.firstIndex(where: { $0.name == name }) {
            runs[index].count += 1
        } else {
            runs.append(TestResults.Run(name: name))
        }
    }

    /// "on iPad (2 times) and iPhone", or "(2 times)" with one device; empty for a single failure there.
    var runsText: String {
        let texts = runs.map { run in
            [run.name, run.count > 1 ? "(\(run.count) times)" : nil].compactMap(\.self).joined(separator: " ")
        }
        let isNamed = runs.contains { $0.name != nil }
        return (isNamed ? "on " : "") + texts.joined(separator: " and ")
    }
}

// MARK: - Text

extension TestResults {
    /// "1,556 passed, 2 skipped", failures first.
    var counts: String {
        var parts: [String] = []
        if failed > 0 {
            parts.append("\(Self.format(failed)) failed")
        }
        if passed > 0 || failed == 0 {
            parts.append("\(Self.format(passed)) passed")
        }
        if skipped > 0 {
            parts.append("\(Self.format(skipped)) skipped")
        }
        if expectedFailures > 0 {
            parts.append("\(Self.format(expectedFailures)) expected failure\(expectedFailures == 1 ? "" : "s")")
        }
        if unknown > 0 {
            parts.append("\(Self.format(unknown)) without a result")
        }
        return parts.joined(separator: ", ")
    }

    /// Each failed test, with its failures indented below it.
    var failureLines: [String] {
        failures.flatMap { test in
            [test.name] + test.issues.flatMap(Self.lines)
        }
    }

    private static func lines(of issue: Issue) -> [String] {
        let place = [issue.location ?? "", issue.runsText].filter { !$0.isEmpty }.joined(separator: " ")
        let message = issue.message.split(separator: "\n", omittingEmptySubsequences: false)
        let first = (place.isEmpty ? "" : place + ": ") + (message.first ?? "")
        return ["  " + first] + message.dropFirst().map { "    " + $0 }
    }

    private static func format(_ count: Int) -> String {
        count.formatted(.number.locale(Locale(identifier: "en_US")))
    }
}

// MARK: - Outcome

/// What to tell the user after a test run.
enum TestOutcome: Equatable {
    case passed(TestResults)
    case failed(TestResults)
    /// xcodebuild was happy, but nothing ran.
    case noTestsRan
    /// xcodebuild failed before running any test, e.g. in the build, and has said why.
    case failedBeforeTests
    case unreadable

    /// `failureCode` is nil when xcodebuild succeeded, `results` when its bundle can't be read.
    init(failureCode: Int32?, results: TestResults?) {
        guard let results else {
            self = .unreadable
            return
        }
        switch (results.total, failureCode) {
        case (0, nil): self = .noTestsRan
        case (0, _): self = .failedBeforeTests
        case (_, nil): self = .passed(results)
        default: self = .failed(results)
        }
    }
}
