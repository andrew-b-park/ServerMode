import AppKit
import Foundation
import SwiftUI

@Observable
final class ServerModeManager {
    // MARK: - Published State
    var isServerModeOn = false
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
        detectServerMode()
        detectCaffeinate()
        detectRemoteManagement()
        detectScreenSharing()
        detectRemoteLogin()
        detectTailscale()
        detectBattery()
    }

    private func detectServerMode() {
        let result = ShellHelper.run("/usr/bin/pmset -g")
        if result.success {
            let output = result.output
            isServerModeOn = output.range(of: #"(?i)sleepdisabled\s+1"#, options: .regularExpression) != nil
        }
        // Sync uptime tracking
        if isServerModeOn && serverModeStartDate == nil {
            serverModeStartDate = Date()
            persistState()
        } else if !isServerModeOn && serverModeStartDate != nil {
            serverModeStartDate = nil
            persistState()
        }
    }

    private func detectCaffeinate() {
        let result = ShellHelper.run("/usr/bin/pgrep caffeinate")
        isCaffeinateRunning = result.success && !result.output.isEmpty
        if isCaffeinateRunning {
            if caffeinatePID == nil, let pid = Int32(result.output.components(separatedBy: "\n").first ?? "") {
                caffeinatePID = pid
                persistState()
            }
        } else {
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
        if result.success && !result.output.isEmpty {
            isScreenSharingOn = result.output.contains("enabled")
        } else {
            isScreenSharingOn = false
        }
        // When Remote Management is ON, Screen Sharing follows it
        if isRemoteManagementOn {
            isScreenSharingOn = true
        }
    }

    private func detectRemoteLogin() {
        let result = ShellHelper.run("/bin/launchctl print system 2>/dev/null | /usr/bin/grep '\"com.openssh.sshd\"'")
        if result.success && !result.output.isEmpty {
            isRemoteLoginOn = result.output.contains("enabled")
        } else {
            isRemoteLoginOn = false
        }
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
        if result.success {
            let output = result.output
            // Parse current percentage
            if let range = output.range(of: #"\d+%"#, options: .regularExpression) {
                batteryPercent = String(output[range])
            }
            // Infer charge limit: if on AC and "not charging", current % is the limit
            let onAC = output.contains("AC attached") || output.contains("AC Power")
            let notCharging = output.contains("not charging")
            if onAC && notCharging {
                batteryLimit = batteryPercent
            } else if onAC && output.contains("charging") {
                // Charging — limit is higher than current, show as "—" (unknown)
                if batteryLimit == "—" || batteryLimit == batteryPercent {
                    batteryLimit = "—"
                }
            }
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

    enum MenuBarState {
        case on, off, error
    }

    // MARK: - Toggle Actions

    func toggleServerMode() {
        if isServerModeOn {
            turnOffServerMode()
        } else {
            turnOnServerMode()
        }
    }

    private func turnOnServerMode() {
        errorMessage = nil
        let pmsetResult = ShellHelper.run(
            "/usr/bin/pmset -a sleep 0 disablesleep 1 displaysleep 10 disksleep 0 hibernatemode 0 womp 1 autorestart 1 ttyskeepawake 1 powernap 0 proximitywake 0",
            sudo: true
        )
        if !pmsetResult.success {
            handleCommandFailure(pmsetResult, context: "pmset ON")
            refreshState()
            return
        }
        isServerModeOn = true
        serverModeStartDate = Date()
        persistState()
        refreshState()
    }

    private func turnOffServerMode() {
        errorMessage = nil
        let pmsetResult = ShellHelper.run(
            "/usr/bin/pmset -a sleep 1 disablesleep 0 displaysleep 10 disksleep 10 hibernatemode 3 womp 1 autorestart 0 ttyskeepawake 1 powernap 1 proximitywake 1",
            sudo: true
        )
        if !pmsetResult.success {
            handleCommandFailure(pmsetResult, context: "pmset OFF")
        }
        isServerModeOn = false
        serverModeStartDate = nil
        persistState()
        refreshState()
    }


    func toggleScreenSharing() {
        // Only works when Remote Management is OFF
        guard !isRemoteManagementOn else { return }
        let result: ShellResult
        if isScreenSharingOn {
            result = ShellHelper.run("/bin/launchctl unload -w /System/Library/LaunchDaemons/com.apple.screensharing.plist", sudo: true)
        } else {
            result = ShellHelper.run("/bin/launchctl load -w /System/Library/LaunchDaemons/com.apple.screensharing.plist", sudo: true)
        }
        if !result.success {
            handleCommandFailure(result, context: "Screen Sharing")
        }
        refreshState()
    }

    func toggleRemoteLogin() {
        let result: ShellResult
        if isRemoteLoginOn {
            result = ShellHelper.run("/bin/launchctl unload -w /System/Library/LaunchDaemons/ssh.plist", sudo: true)
        } else {
            result = ShellHelper.run("/bin/launchctl load -w /System/Library/LaunchDaemons/ssh.plist", sudo: true)
        }
        if !result.success {
            handleCommandFailure(result, context: "Remote Login")
        }
        refreshState()
    }

    func toggleCaffeinate() {
        if isCaffeinateRunning {
            stopCaffeinate()
            isCaffeinateRunning = false
        } else {
            startCaffeinate()
        }
        persistState()
        refreshState()
    }

    func openTailscale() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Tailscale.app"))
    }

    func toggleRemoteManagement() {
        let kickstart = "/System/Library/CoreServices/RemoteManagement/ARDAgent.app/Contents/Resources/kickstart"
        let result: ShellResult
        if isRemoteManagementOn {
            result = ShellHelper.run("\(kickstart) -deactivate -configure -access -off", sudo: true)
        } else {
            // Don't use -restart -agent to avoid triggering notification permission prompts
            result = ShellHelper.run("\(kickstart) -activate -configure -access -on -privs -all", sudo: true)
        }
        if !result.success {
            handleCommandFailure(result, context: "Remote Management")
        }
        refreshState()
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

    // MARK: - Sudo Check

    private func isSudoFailure(_ result: ShellResult) -> Bool {
        result.output.contains("password is required") ||
        result.output.contains("a]password") ||
        result.output.contains("Sorry, try again")
    }

    private func handleCommandFailure(_ result: ShellResult, context: String) {
        if isSudoFailure(result) {
            needsSudoSetup = true
            errorMessage = "Sudo access needed"
        } else {
            errorMessage = "\(context) failed"
        }
        logError("\(context) failed: \(result.output)")
    }

    // MARK: - Logging

    private func logError(_ message: String) {
        let logPath = NSHomeDirectory() + "/Library/Logs/ServerMode.log"
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let entry = "[\(timestamp)] \(message)\n"
        if let handle = FileHandle(forWritingAtPath: logPath) {
            handle.seekToEndOfFile()
            handle.write(entry.data(using: .utf8)!)
            handle.closeFile()
        } else {
            FileManager.default.createFile(atPath: logPath, contents: entry.data(using: .utf8))
        }
    }
}
