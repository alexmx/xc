import Foundation
import Testing
@testable import xc

@Suite("ResultBundle Tests", .timeLimit(.minutes(1)))
struct ResultBundleTests {
    private let root = NSTemporaryDirectory() + "xc-test-\(UUID().uuidString)"

    private func withRoot(_ body: () async throws -> Void) async throws {
        try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: root) }
        try await body()
    }

    private func createFolder(_ path: String) throws {
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    }

    // MARK: - Choosing the bundle

    @Test("a test action without a bundle path gets a temporary one", arguments: ["test", "test-without-building"])
    func temporary(action: String) throws {
        let arguments = ["xcodebuild", action, "-scheme", "App"]
        let bundle = try #require(ResultBundle(for: arguments, in: root))
        #expect(bundle.isTemporary)
        #expect(bundle.path.hasPrefix(NSTemporaryDirectory()))
        #expect(bundle.arguments == arguments + ["-resultBundlePath", bundle.path])
    }

    @Test("a bundle path already in the arguments is used, relative to the project, and not added twice", arguments: [
        ("out/tests.xcresult", false),
        ("/out/tests.xcresult", true)
    ])
    func given(path: String, isAbsolute: Bool) throws {
        let arguments = ["xcodebuild", "test", "-resultBundlePath", path, "-quiet"]
        let bundle = try #require(ResultBundle(for: arguments, in: root))
        #expect(!bundle.isTemporary)
        #expect(bundle.path == (isAbsolute ? path : root + "/" + path))
        #expect(bundle.arguments == arguments)
    }

    @Test("a path starting with ~ is in the home folder, where xcodebuild writes it")
    func givenInHome() throws {
        let arguments = ["xcodebuild", "test", "-resultBundlePath", "~/out/tests.xcresult"]
        let bundle = try #require(ResultBundle(for: arguments, in: root))
        #expect(bundle.path == NSHomeDirectory() + "/out/tests.xcresult")
        #expect(bundle.arguments == arguments)
    }

    @Test("the path is found wherever the config or command line sets it")
    func givenInAnyPlace() throws {
        func path(_ command: CommandConfig, extraArgs: [String] = []) throws -> String? {
            let config = ConfigLoader.LoadedConfig(
                project: ProjectConfig(commands: ["test": command]),
                global: nil,
                projectRoot: root
            )
            let resolved = try CommandResolver.resolve(
                commandName: "test", variant: nil, config: config, destOverride: nil, extraArgs: extraArgs
            )
            guard case .xcodebuild(let arguments, _) = resolved.action else { return nil }
            return ResultBundle(for: arguments, in: root)?.path
        }
        let flag = ["-resultBundlePath", "/out.xcresult"]
        #expect(try path(CommandConfig(resultBundlePath: "/out.xcresult")) == "/out.xcresult")
        #expect(try path(CommandConfig(extraArgs: flag)) == "/out.xcresult")
        #expect(try path(CommandConfig(), extraArgs: flag) == "/out.xcresult")
    }

    @Test("other actions, listing the tests and a flag without its value are left alone", arguments: [
        ["xcodebuild", "build", "-scheme", "App"],
        ["xcodebuild", "build-for-testing"],
        ["xcodebuild", "test", "-enumerate-tests"],
        ["xcodebuild", "test", "-resultBundlePath"]
    ])
    func notReported(arguments: [String]) {
        #expect(ResultBundle(for: arguments, in: root) == nil)
    }

    @Test("a bundle left by an earlier run is not read as this run's")
    func existingBundle() async throws {
        try await withRoot {
            try createFolder(root + "/old.xcresult")
            let arguments = ["xcodebuild", "test", "-resultBundlePath", "old.xcresult"]
            #expect(ResultBundle(for: arguments, in: root) == nil)
        }
    }

    // MARK: - Earlier temporary bundles

    /// Create `names` in `root`, each modified this many minutes ago, and return what a cleanup leaves.
    private func remaining(after names: [(name: String, minutesAgo: Double)]) throws -> Set<String> {
        let now = Date()
        for (name, minutesAgo) in names {
            try createFolder(root + "/" + name)
            let modified = now.addingTimeInterval(-minutesAgo * 60)
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: root + "/" + name)
        }
        ResultBundle.deleteOldTemporaryBundles(in: root, now: now)
        return try Set(FileManager.default.contentsOfDirectory(atPath: root))
    }

    @Test("of the temporary bundles over an hour old, only the 5 newest stay")
    func deletesOldBundles() async throws {
        try await withRoot {
            let old = (1...7).map { (name: "xc-test-\($0).xcresult", minutesAgo: 60 + Double($0)) }
            let remaining = try remaining(after: old.shuffled())
            #expect(remaining == Set(old.prefix(5).map(\.name)))
        }
    }

    @Test("bundles from the last hour all stay, and count towards the 5")
    func keepsRecentBundles() async throws {
        try await withRoot {
            let recent = (1...6).map { (name: "xc-test-\($0).xcresult", minutesAgo: Double($0)) }
            let old = [(name: "xc-test-old.xcresult", minutesAgo: 61.0)]
            let remaining = try remaining(after: old + recent)
            #expect(remaining == Set(recent.map(\.name)))
        }
    }

    @Test("files xc didn't name stay, however old")
    func keepsOtherFiles() async throws {
        try await withRoot {
            let bundles = (1...5).map { (name: "xc-test-\($0).xcresult", minutesAgo: Double($0)) }
            let others = ["mine.xcresult", "xc-test-folder", "ResultBundle_1.xcresult"]
                .map { (name: $0, minutesAgo: 10000.0) }
            let remaining = try remaining(after: bundles + others)
            #expect(remaining == Set((bundles + others).map(\.name)))
        }
    }

    @Test("a temporary folder that can't be read is ignored")
    func missingFolder() {
        ResultBundle.deleteOldTemporaryBundles(in: root + "/missing")
    }

    // MARK: - Reporting

    @Test("results that can't be read don't fail the run, and the bundle stays", arguments: [nil, 65])
    func unreadable(failureCode: Int32?) async throws {
        try await withRoot {
            let arguments = ["xcodebuild", "test", "-resultBundlePath", "broken.xcresult"]
            let bundle = try #require(ResultBundle(for: arguments, in: root))
            try createFolder(bundle.path)
            try await RunCommand.reportTests(in: bundle, failureCode: failureCode)
            #expect(bundle.exists)
        }
    }

    @Test("a successful run that wrote no bundle, such as a query, passes")
    func noBundle() async throws {
        let bundle = try #require(ResultBundle(for: ["xcodebuild", "test", "-showdestinations"], in: root))
        try await RunCommand.reportTests(in: bundle, failureCode: nil)
    }
}
