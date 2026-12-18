import Foundation

enum XCError: LocalizedError {
    case configNotFound(directory: String, searchedParents: Bool)
    case invalidConfig(String)
    case invalidCommand(String, reason: String)
    case unknownCommand(String, available: [String])
    case unknownVariant(String, String, available: [String])
    case unknownMember(String, available: [String])
    case memberFailed(String, underlying: String)
    case fanOutFailed([String])
    case buildFailed(Int32)
    case noTestsRan(filtered: Bool)
    case hookFailed(String, Int32)
    case scriptFailed(String, Int32)
    case badStep(command: String, step: String, underlying: String)
    case stepsLoop([String])
    case stepsFailed([String])

    var errorDescription: String? {
        switch self {
        case .configNotFound(let directory, searchedParents: true):
            "No xc.yaml (or xc.yml) found in \(directory) or any parent directory. "
                + "Create one with a 'commands' section to get started."
        case .configNotFound(let directory, searchedParents: false):
            "No xc.yaml (or xc.yml) found in \(directory)."
        case .invalidConfig(let reason):
            "Invalid xc.yaml: \(reason)"
        case .invalidCommand(let input, let reason):
            "Invalid command '\(input)': \(reason)."
        case .unknownCommand(let name, let available):
            "Unknown command '\(name)'. Available commands: \(available.sorted().joined(separator: ", "))."
        case .unknownVariant(let command, let variant, let available):
            available.isEmpty
                ? "Unknown variant '\(variant)' for command '\(command)'. No variants are defined."
                : "Unknown variant '\(variant)' for command '\(command)'. Available variants: \(available.sorted().joined(separator: ", "))."
        case .unknownMember(let name, let available):
            available.isEmpty
                ? "Unknown member '\(name)'. No members are defined in xc.yaml."
                : "Unknown member '\(name)'. Available members: \(available.sorted().joined(separator: ", "))."
        case .memberFailed(let name, let underlying):
            "Member '\(name)': \(underlying)"
        case .fanOutFailed(let names):
            "Failed in \(names.count) member(s): \(names.sorted().joined(separator: ", "))."
        case .buildFailed(let code):
            "xcodebuild exited with code \(code)."
        case .noTestsRan(filtered: false):
            "No tests ran."
        case .noTestsRan(filtered: true):
            "No tests ran. Check -only-testing: Swift Testing names need their parentheses and argument labels, "
                + "e.g. 'AppTests/loads()' or 'AppTests/adds(a:b:)'."
        case .scriptFailed(let name, let code):
            "Command '\(name)' exited with code \(code)."
        case .badStep(let command, let step, let underlying):
            "Step '\(step)' of '\(command)': \(underlying)"
        case .stepsLoop(let chain):
            "Steps of '\(chain.first ?? "")' loop: \(chain.joined(separator: " → "))."
        case .stepsFailed(let steps) where steps.count == 1:
            "Step '\(steps[0])' failed."
        case .stepsFailed(let steps):
            "Steps failed: \(steps.joined(separator: ", "))."
        case .hookFailed(let label, let code):
            "Hook '\(label)' failed with exit code \(code)."
        }
    }
}
