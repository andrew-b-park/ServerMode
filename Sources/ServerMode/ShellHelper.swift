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
        } catch {
            return ShellResult(output: error.localizedDescription, exitCode: -1)
        }

        // Read pipe BEFORE waitUntilExit to avoid deadlock if output fills the buffer
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return ShellResult(output: output, exitCode: process.terminationStatus)
    }
}
