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
            self.path = NSTemporaryDirectory() + Self.temporaryPrefix + UUID().uuidString + Self.temporarySuffix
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

// MARK: - Earlier temporary bundles

extension ResultBundle {
    private static let temporaryPrefix = "xc-test-"
    private static let temporarySuffix = ".xcresult"

    /// How many temporary bundles of failed runs stay, across all projects.
    static let keptCount = 5
    /// Newer bundles always stay: a test run in another terminal may still be writing one.
    static let minimumAge: TimeInterval = 60 * 60

    /// Delete the temporary bundles that failed runs left, except the newest. A failure to
    /// delete is ignored, as it has nothing to do with the test run that is about to start.
    static func deleteOldTemporaryBundles(in directory: String = NSTemporaryDirectory(), now: Date = Date()) {
        let fileManager = FileManager.default
        let names = (try? fileManager.contentsOfDirectory(atPath: directory)) ?? []
        let bundles = names
            .filter { $0.hasPrefix(temporaryPrefix) && $0.hasSuffix(temporarySuffix) }
            .compactMap { name -> (path: String, modified: Date)? in
                let path = (directory as NSString).appendingPathComponent(name)
                let attributes = try? fileManager.attributesOfItem(atPath: path)
                return (attributes?[.modificationDate] as? Date).map { (path, $0) }
            }
            .sorted { $0.modified > $1.modified }

        for bundle in bundles.dropFirst(keptCount) where now.timeIntervalSince(bundle.modified) > minimumAge {
            try? fileManager.removeItem(atPath: bundle.path)
        }
    }
}
