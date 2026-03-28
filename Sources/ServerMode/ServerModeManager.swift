import AppKit
import Foundation
import SwiftUI

@Observable
final class ServerModeManager {
    // MARK: - State
    var isPmsetSleepDisabled = false
    var isCaffeinateRunning = false
    var isScreenSharingOn = false
    var isRemoteManagementOn = false
    var isRemoteLoginOn = false
    var tailscaleStatus = "Unknown"
    var batteryPercent = "—"
    var batteryLimit = "—"
    var errorMessage: String?
    var serverModeStartDate: Date?
    var needsSudoSetup = false
    var isRemoteManagementToggling = false

    var isServerModeOn: Bool {
        isPmsetSleepDisabled && isRemoteManagementOn && isRemoteLoginOn && isCaffeinateRunning && tailscaleStatus == "Connected"
    }

    // MARK: - Constants
    private static let pmsetOnCmd = "/usr/bin/pmset -a sleep 0 disablesleep 1 displaysleep 10 disksleep 0 hibernatemode 0 womp 1 autorestart 1 ttyskeepawake 1 powernap 0 proximitywake 0"
    private static let pmsetOffCmd = "/usr/bin/pmset -a sleep 1 disablesleep 0 displaysleep 10 disksleep 10 hibernatemode 3 womp 1 autorestart 0 ttyskeepawake 1 powernap 1 proximitywake 1"
    private static let kickstartPath = "/System/Library/CoreServices/RemoteManagement/ARDAgent.app/Contents/Resources/kickstart"

    // MARK: - Internal
    private var caffeinatePID: Int32?
    private var caffeinateProcess: Process?
    private var pollTimer: Timer?

    init() {
        loadPersistedState()
        refreshState()
        startPolling()
    }

    deinit {
        pollTimer?.invalidate()
    }

    // MARK: - Persistence

    private func loadPersistedState() {
        let defaults = UserDefaults.standard
        if let pid = defaults.object(forKey: "caffeinatePID") as? Int32 {
            caffeinatePID = pid
        }
        if let date = defaults.object(forKey: "serverModeStartDate") as? Date {
            serverModeStartDate = date
        }
    }

    private func persistState() {
        let defaults = UserDefaults.standard
        if let pid = caffeinatePID {
            defaults.set(pid, forKey: "caffeinatePID")
        } else {
            defaults.removeObject(forKey: "caffeinatePID")
        }
        if let date = serverModeStartDate {
            defaults.set(date, forKey: "serverModeStartDate")
        } else {
            defaults.removeObject(forKey: "serverModeStartDate")
        }
    }

    // MARK: - Polling

    private func startPolling() {
        pollTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            self?.refreshState()
        }
    }

    // MARK: - State Detection

    func refreshState() {
        detectPmset()
        detectCaffeinate()
        detectRemoteManagement()
        detectScreenSharing()
        detectRemoteLogin()
        detectTailscale()
        detectBattery()

        // Sync uptime tracking
        if isPmsetSleepDisabled && serverModeStartDate == nil {
            serverModeStartDate = Date()
            persistState()
        } else if !isPmsetSleepDisabled && serverModeStartDate != nil {
            serverModeStartDate = nil
            persistState()
        }
    }

    private func detectPmset() {
        let result = ShellHelper.run("/usr/bin/pmset -g")
        if result.success {
            isPmsetSleepDisabled = result.output.range(of: #"(?i)sleepdisabled\s+1"#, options: .regularExpression) != nil
        }
    }

    private func detectCaffeinate() {
        let result = ShellHelper.run("/usr/bin/pgrep caffeinate")
        let wasRunning = isCaffeinateRunning
        isCaffeinateRunning = result.success && !result.output.isEmpty
        if isCaffeinateRunning {
            if caffeinatePID == nil, let pid = Int32(result.output.components(separatedBy: "\n").first ?? "") {
                caffeinatePID = pid
                persistState()
            }
        } else if wasRunning {
            caffeinatePID = nil
            caffeinateProcess = nil
            persistState()
        }
    }

    private func detectRemoteManagement() {
        let result = ShellHelper.run("/usr/bin/pgrep -x ARDAgent")
        isRemoteManagementOn = result.success && !result.output.isEmpty
    }

    private func detectScreenSharing() {
        let result = ShellHelper.run("/bin/launchctl print system 2>/dev/null | /usr/bin/grep '\"com.apple.screensharing\"'")
        isScreenSharingOn = result.success && result.output.contains("enabled")
    }

    private func detectRemoteLogin() {
        let result = ShellHelper.run("/bin/launchctl print system 2>/dev/null | /usr/bin/grep '\"com.openssh.sshd\"'")
        isRemoteLoginOn = result.success && result.output.contains("enabled")
    }

    private func detectTailscale() {
        let result = ShellHelper.run("/opt/homebrew/bin/tailscale status 2>/dev/null || /usr/local/bin/tailscale status 2>/dev/null")
        if result.success {
            tailscaleStatus = "Connected"
        } else if result.output.lowercased().contains("stopped") {
            tailscaleStatus = "Stopped"
        } else {
            tailscaleStatus = "Disconnected"
        }
    }

    private func detectBattery() {
        let result = ShellHelper.run("/usr/bin/pmset -g batt")
        guard result.success else { return }
        let output = result.output
        if let range = output.range(of: #"\d+%"#, options: .regularExpression) {
            batteryPercent = String(output[range])
        }
        let onAC = output.contains("AC attached") || output.contains("AC Power")
        if onAC && output.contains("not charging") {
            batteryLimit = batteryPercent
        }
    }

    // MARK: - Computed

    var uptimeString: String {
        guard let start = serverModeStartDate else { return "Sleep enabled" }
        let interval = Date().timeIntervalSince(start)
        let days = Int(interval) / 86400
        let hours = (Int(interval) % 86400) / 3600
        let minutes = (Int(interval) % 3600) / 60
        if days > 0 {
            return "Uptime: \(days)d \(hours)h \(minutes)m"
        } else if hours > 0 {
            return "Uptime: \(hours)h \(minutes)m"
        } else {
            return "Uptime: \(minutes)m"
        }
    }

    var menuBarState: MenuBarState {
        if errorMessage != nil { return .error }
        if isServerModeOn && tailscaleStatus == "Disconnected" { return .error }
        return isServerModeOn ? .on : .off
    }

    enum MenuBarState: Equatable {
        case on, off, error
    }

    // MARK: - Master Toggle

    func toggleServerMode() {
        let turnOn = !isServerModeOn
        if turnOn {
            turnOnEverything()
        } else {
            turnOffEverything()
        }
    }

    private func turnOnEverything() {
        errorMessage = nil
        if !isCaffeinateRunning { startCaffeinate() }

        runInBackground { [self] in
            let pmset = ShellHelper.run(Self.pmsetOnCmd, sudo: true)
            if !pmset.success { self.handleFailure(pmset, context: "pmset") }

            if !self.isRemoteLoginOn {
                let ssh = ShellHelper.run("/bin/launchctl load -w /System/Library/LaunchDaemons/ssh.plist", sudo: true)
                if !ssh.success { self.handleFailure(ssh, context: "SSH") }
            }

            if !self.isRemoteManagementOn {
                DispatchQueue.main.async { self.isRemoteManagementToggling = true }
                let rm = ShellHelper.run("\(Self.kickstartPath) -activate", sudo: true)
                DispatchQueue.main.async { self.isRemoteManagementToggling = false }
                if !rm.success { self.handleFailure(rm, context: "Remote Management") }
            }

            if self.tailscaleStatus != "Connected" {
                ShellHelper.run("/opt/homebrew/bin/tailscale up 2>/dev/null || /usr/local/bin/tailscale up 2>/dev/null")
            }

            DispatchQueue.main.async {
                self.serverModeStartDate = Date()
                self.persistState()
                self.refreshState()
            }
        }
    }

    private func turnOffEverything() {
        errorMessage = nil
        if isCaffeinateRunning {
            stopCaffeinate()
            isCaffeinateRunning = false
        }

        runInBackground { [self] in
            let pmset = ShellHelper.run(Self.pmsetOffCmd, sudo: true)
            if !pmset.success { self.handleFailure(pmset, context: "pmset") }

            if self.isRemoteLoginOn {
                let ssh = ShellHelper.run("/bin/launchctl unload -w /System/Library/LaunchDaemons/ssh.plist", sudo: true)
                if !ssh.success { self.handleFailure(ssh, context: "SSH") }
            }

            if self.isRemoteManagementOn {
                DispatchQueue.main.async { self.isRemoteManagementToggling = true }
                let rm = ShellHelper.run("\(Self.kickstartPath) -deactivate", sudo: true)
                DispatchQueue.main.async { self.isRemoteManagementToggling = false }
                if !rm.success { self.handleFailure(rm, context: "Remote Management") }
            }

            if self.tailscaleStatus == "Connected" {
                ShellHelper.run("/opt/homebrew/bin/tailscale down 2>/dev/null || /usr/local/bin/tailscale down 2>/dev/null")
            }

            DispatchQueue.main.async {
                self.serverModeStartDate = nil
                self.persistState()
                self.refreshState()
            }
        }
    }

    // MARK: - Individual Toggles

    func togglePmset() {
        let turnOn = !isPmsetSleepDisabled
        runInBackground {
            let result = ShellHelper.run(turnOn ? Self.pmsetOnCmd : Self.pmsetOffCmd, sudo: true)
            if !result.success { self.handleFailure(result, context: "pmset") }
            DispatchQueue.main.async { self.refreshState() }
        }
    }

    func toggleScreenSharing() {
        guard !isRemoteManagementOn else { return }
        let turnOn = !isScreenSharingOn
        runInBackground {
            let cmd = turnOn
                ? "/bin/launchctl load -w /System/Library/LaunchDaemons/com.apple.screensharing.plist"
                : "/bin/launchctl unload -w /System/Library/LaunchDaemons/com.apple.screensharing.plist"
            let result = ShellHelper.run(cmd, sudo: true)
            if !result.success { self.handleFailure(result, context: "Screen Sharing") }
            DispatchQueue.main.async { self.refreshState() }
        }
    }

    func toggleRemoteLogin() {
        let turnOn = !isRemoteLoginOn
        runInBackground {
            let cmd = turnOn
                ? "/bin/launchctl load -w /System/Library/LaunchDaemons/ssh.plist"
                : "/bin/launchctl unload -w /System/Library/LaunchDaemons/ssh.plist"
            let result = ShellHelper.run(cmd, sudo: true)
            if !result.success { self.handleFailure(result, context: "Remote Login") }
            DispatchQueue.main.async { self.refreshState() }
        }
    }

    func toggleCaffeinate() {
        if isCaffeinateRunning {
            stopCaffeinate()
            isCaffeinateRunning = false
        } else {
            startCaffeinate()
        }
        persistState()
    }

    func toggleRemoteManagement() {
        let turnOn = !isRemoteManagementOn
        isRemoteManagementToggling = true
        isRemoteManagementOn = turnOn
        runInBackground {
            let result = ShellHelper.run(
                turnOn ? "\(Self.kickstartPath) -activate" : "\(Self.kickstartPath) -deactivate",
                sudo: true
            )
            DispatchQueue.main.async {
                self.isRemoteManagementToggling = false
                if !result.success {
                    self.isRemoteManagementOn = !turnOn
                    self.errorMessage = "Remote Management: denied"
                    DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                        if self.errorMessage == "Remote Management: denied" {
                            self.errorMessage = nil
                        }
                    }
                }
                self.refreshState()
            }
        }
    }

    func toggleTailscale() {
        if tailscaleStatus == "Connected" {
            runInBackground {
                ShellHelper.run("/opt/homebrew/bin/tailscale down 2>/dev/null || /usr/local/bin/tailscale down 2>/dev/null")
                DispatchQueue.main.async { self.refreshState() }
            }
        } else {
            runInBackground {
                ShellHelper.run("/opt/homebrew/bin/tailscale up 2>/dev/null || /usr/local/bin/tailscale up 2>/dev/null")
                DispatchQueue.main.async { self.refreshState() }
            }
        }
    }

    // MARK: - Helpers

    private func runInBackground(_ work: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { work() }
    }

    private func startCaffeinate() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        process.arguments = ["-s"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            caffeinateProcess = process
            caffeinatePID = process.processIdentifier
            isCaffeinateRunning = true
        } catch {
            errorMessage = "caffeinate failed to start"
            logError("caffeinate launch failed: \(error.localizedDescription)")
        }
    }

    private func stopCaffeinate() {
        if let process = caffeinateProcess, process.isRunning {
            process.terminate()
        }
        caffeinateProcess = nil
        if let pid = caffeinatePID {
            ShellHelper.run("/bin/kill \(pid)")
        }
        caffeinatePID = nil
    }

    private func handleFailure(_ result: ShellResult, context: String) {
        if result.output.contains("password is required") || result.output.contains("Sorry, try again") {
            needsSudoSetup = true
            errorMessage = "Sudo access needed"
        } else {
            errorMessage = "\(context) failed"
        }
        logError("\(context) failed: \(result.output)")
    }

    private func logError(_ message: String) {
        let logPath = NSHomeDirectory() + "/Library/Logs/ServerMode.log"
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let entry = "[\(timestamp)] \(message)\n"
        if let handle = FileHandle(forWritingAtPath: logPath) {
            handle.seekToEndOfFile()
            if let data = entry.data(using: .utf8) {
                handle.write(data)
            }
            handle.closeFile()
        } else {
            FileManager.default.createFile(atPath: logPath, contents: entry.data(using: .utf8))
        }
    }
}
