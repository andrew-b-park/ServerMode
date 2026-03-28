import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    let manager = ServerModeManager()
    private var iconTimer: Timer?
    private var lastIconState: ServerModeManager.MenuBarState?
    private var iconCanvasSize: NSSize?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            updateMenuBarIcon()
            button.action = #selector(togglePopover)
            button.target = self
        }

        popover = NSPopover()
        popover.contentSize = NSSize(width: 260, height: 320)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(
            rootView: PopoverView(manager: manager, quitAction: { [weak self] in
                self?.handleQuit()
            }, setupAction: { [weak self] in
                self?.handleSetupButton()
            })
        )

        startIconPolling()

        if !isSudoersInstalled() {
            manager.needsSudoSetup = true
            showFirstLaunchSetup()
        }
    }

    // MARK: - Icon

    private func startIconPolling() {
        iconTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                let current = self.manager.menuBarState
                if current != self.lastIconState {
                    self.lastIconState = current
                    self.updateMenuBarIcon()
                }
            }
        }
    }

    private func computeIconCanvasSize() {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let filledSize = NSImage(systemSymbolName: "square.2.layers.3d.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)?.size ?? .zero
        let outlineSize = NSImage(systemSymbolName: "square.2.layers.3d", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)?.size ?? .zero
        iconCanvasSize = NSSize(
            width: max(filledSize.width, outlineSize.width),
            height: max(filledSize.height, outlineSize.height)
        )
    }

    private func updateMenuBarIcon() {
        guard let button = statusItem.button else { return }
        if iconCanvasSize == nil { computeIconCanvasSize() }
        guard let canvas = iconCanvasSize else { return }

        let symbolName = manager.menuBarState == .on
            ? "square.2.layers.3d.fill"
            : "square.2.layers.3d"

        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        if let original = NSImage(systemSymbolName: symbolName, accessibilityDescription: "ServerMode")?.withSymbolConfiguration(config) {
            let fixedImage = NSImage(size: canvas, flipped: false) { _ in
                let x = (canvas.width - original.size.width) / 2
                let y = (canvas.height - original.size.height) / 2
                original.draw(in: NSRect(x: x, y: y, width: original.size.width, height: original.size.height))
                return true
            }
            fixedImage.isTemplate = true
            button.image = fixedImage
        }
        button.title = ""
        button.imagePosition = .imageOnly
    }

    // MARK: - Popover

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
            DispatchQueue.main.async { [weak self] in
                self?.manager.refreshState()
            }
        }
    }

    // MARK: - Quit

    private var isQuitting = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isQuitting { return .terminateNow }
        if manager.isPmsetSleepDisabled {
            handleQuit()
            return .terminateCancel
        }
        return .terminateNow
    }

    private func handleQuit() {
        if isQuitting { NSApp.terminate(nil); return }
        if manager.isPmsetSleepDisabled {
            let alert = NSAlert()
            alert.messageText = "Sleep prevention is still active"
            alert.informativeText = "Turn off before quitting?"
            alert.addButton(withTitle: "Turn Off & Quit")
            alert.addButton(withTitle: "Quit Anyway")
            alert.addButton(withTitle: "Cancel")
            alert.alertStyle = .warning

            let response = alert.runModal()
            switch response {
            case .alertFirstButtonReturn:
                isQuitting = true
                turnOffAllServicesSynchronously()
                NSApp.terminate(nil)
            case .alertSecondButtonReturn:
                isQuitting = true
                NSApp.terminate(nil)
            default:
                break
            }
        } else {
            NSApp.terminate(nil)
        }
    }

    // MARK: - Setup

    func handleSetupButton() {
        if isSudoersInstalled() {
            let alert = NSAlert()
            alert.messageText = "Uninstall sudo access?"
            alert.informativeText = "This will remove the passwordless sudo rules for ServerMode. Toggles will stop working until you set up again."
            alert.addButton(withTitle: "Uninstall")
            alert.addButton(withTitle: "Cancel")
            alert.alertStyle = .warning

            if alert.runModal() == .alertFirstButtonReturn {
                // Turn off all services synchronously BEFORE removing sudo access
                turnOffAllServicesSynchronously()
                runSudoersUninstall()
                NSApp.terminate(nil)
            }
        } else {
            showFirstLaunchSetup()
        }
    }

    private func showFirstLaunchSetup() {
        let alert = NSAlert()
        alert.messageText = "Set up ServerMode"
        alert.informativeText = "ServerMode needs passwordless sudo access to toggle sleep settings, Screen Sharing, and SSH.\n\nClicking \"Set Up\" will ask for your admin password once to configure this."
        alert.addButton(withTitle: "Set Up")
        alert.addButton(withTitle: "Later")
        alert.alertStyle = .informational

        if alert.runModal() == .alertFirstButtonReturn {
            runSudoersSetup()
            manager.needsSudoSetup = false
            manager.refreshState()
        }
    }

    private func isSudoersInstalled() -> Bool {
        let result = ShellHelper.run("/usr/bin/sudo -n /usr/bin/pmset -g 2>&1")
        return result.success && !result.output.contains("password is required")
    }

    private func runSudoersSetup() {
        let lines = [
            "%admin ALL=(ALL) NOPASSWD: /usr/bin/pmset",
            "%admin ALL=(ALL) NOPASSWD: /bin/launchctl",
            "%admin ALL=(ALL) NOPASSWD: /System/Library/CoreServices/RemoteManagement/ARDAgent.app/Contents/Resources/kickstart"
        ]
        let content = lines.joined(separator: "\n") + "\n"
        let tmpPath = NSTemporaryDirectory() + "servermode_sudoers"

        do {
            try content.write(toFile: tmpPath, atomically: true, encoding: .utf8)
        } catch {
            manager.errorMessage = "Setup failed"
            return
        }

        let shellCmd = "cp '\(tmpPath)' /etc/sudoers.d/servermode && chmod 440 /etc/sudoers.d/servermode && rm -f '\(tmpPath)'"
        let script = "do shell script \"\(shellCmd)\" with administrator privileges"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]

        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus != 0 {
                manager.errorMessage = "Setup failed"
            }
        } catch {
            manager.errorMessage = "Setup failed"
        }
    }

    private func turnOffAllServicesSynchronously() {
        // pmset — restore normal sleep
        if manager.isPmsetSleepDisabled {
            ShellHelper.run(
                "/usr/bin/pmset -a sleep 1 disablesleep 0 displaysleep 10 disksleep 10 hibernatemode 3 womp 1 autorestart 0 ttyskeepawake 1 powernap 1 proximitywake 1",
                sudo: true
            )
        }
        // Caffeinate
        if manager.isCaffeinateRunning {
            manager.toggleCaffeinate()
        }
        // SSH
        if manager.isRemoteLoginOn {
            ShellHelper.run("/bin/launchctl unload -w /System/Library/LaunchDaemons/ssh.plist", sudo: true)
        }
        // Remote Management
        if manager.isRemoteManagementOn {
            ShellHelper.run(
                "/System/Library/CoreServices/RemoteManagement/ARDAgent.app/Contents/Resources/kickstart -deactivate",
                sudo: true
            )
        }
        // Tailscale
        if manager.tailscaleStatus == "Connected" {
            ShellHelper.run("/opt/homebrew/bin/tailscale down 2>/dev/null || /usr/local/bin/tailscale down 2>/dev/null")
        }
    }

    private func runSudoersUninstall() {
        let script = "do shell script \"rm -f /etc/sudoers.d/servermode\" with administrator privileges"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            manager.errorMessage = "Uninstall failed"
        }
    }
}
