import Foundation

struct ShellResult {
    let output: String
    let exitCode: Int32
    var success: Bool { exitCode == 0 }
}

enum ShellHelper {
    @discardableResult
    static func run(_ command: String, sudo: Bool = false) -> ShellResult {
        let process = Process()
        let pipe = Pipe()

        let fullCommand = sudo ? "/usr/bin/sudo -n \(command)" : command
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", fullCommand]
        process.standardOutput = pipe
        process.standardError = pipe

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return ShellResult(output: error.localizedDescription, exitCode: -1)
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return ShellResult(output: output, exitCode: process.terminationStatus)
    }

    /// Launch a background process directly (no shell wrapper), return its PID
    static func launchDirect(_ executable: String, arguments: [String] = []) -> Int32? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            return process.processIdentifier
        } catch {
            return nil
        }
    }
}
