import Foundation

/// The result bundle a test run will write, for xc to read afterwards.
struct ResultBundle {
    let path: String
    /// Whether xc chose the path, so it can delete the bundle. One the user asked for is theirs.
    let isTemporary: Bool
    /// The xcodebuild arguments, with the bundle's path added if they didn't have one.
    let arguments: [String]

    /// nil when there will be no results to report: another action, a query, or a bundle that
    /// already exists, which xcodebuild refuses to replace and would be read as this run's.
    init?(for arguments: [String], in projectRoot: String) {
        guard arguments.count > 1, CommandResolver.testActions.contains(arguments[1]) else { return nil }
        // Lists the tests but writes a bundle, as if it had run none. Other queries write nothing.
        guard !arguments.contains("-enumerate-tests") else { return nil }

        if let flag = arguments.lastIndex(of: "-resultBundlePath") {
            guard flag + 1 < arguments.count else { return nil }
            // xcodebuild expands ~ itself, as no shell did.
            let value = (arguments[flag + 1] as NSString).expandingTildeInPath
            self.path = value.hasPrefix("/") ? value : projectRoot + "/" + value
            self.isTemporary = false
            self.arguments = arguments
        } else {
            self.path = NSTemporaryDirectory() + "xc-test-\(UUID().uuidString).xcresult"
            self.isTemporary = true
            self.arguments = arguments + ["-resultBundlePath", path]
        }
        if exists { return nil }
    }

    var exists: Bool {
        FileManager.default.fileExists(atPath: path)
    }

    /// The results in the bundle, or nil if they can't be read.
    func read() async -> TestResults? {
        let arguments = ["xcresulttool", "get", "test-results", "tests", "--path", path, "--compact"]
        guard let data = await Capture.xcrun(arguments) else { return nil }
        return try? TestResults(json: data)
    }

    func deleteIfTemporary() {
        if isTemporary {
            try? FileManager.default.removeItem(atPath: path)
        }
    }
}
