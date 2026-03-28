import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    let manager = ServerModeManager()
    private var observation: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Hide dock icon — menu bar only
        NSApp.setActivationPolicy(.accessory)

        // Create status item
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        if let button = statusItem.button {
            updateMenuBarIcon()
            button.action = #selector(togglePopover)
            button.target = self
        }

        // Create popover
        popover = NSPopover()
        popover.contentSize = NSSize(width: 300, height: 400)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(
            rootView: PopoverView(manager: manager, quitAction: { [weak self] in
                self?.handleQuit()
            }, sudoSetupAction: { [weak self] in
                self?.promptSudoersSetup()
            })
        )

        // Observe manager state to update icon
        startObserving()

        // Check if sudoers is set up
        checkSudoersSetup()
    }

    private func startObserving() {
        observation = withObservationTracking {
            _ = self.manager.menuBarState
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                self?.updateMenuBarIcon()
                self?.startObserving()
            }
        }
    }

    private func updateMenuBarIcon() {
        guard let button = statusItem.button else { return }

        let state = manager.menuBarState
        let symbolName: String
        switch state {
        case .on:
            symbolName = "externaldrive.connected.to.line.below.fill"
        case .off, .error:
            symbolName = "externaldrive.connected.to.line.below"
        }

        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "ServerMode")?.withSymbolConfiguration(config)
        image?.isTemplate = true
        button.image = image
        button.imagePosition = .imageOnly
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            manager.refreshState()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func handleQuit() {
        if manager.isServerModeOn {
            let alert = NSAlert()
            alert.messageText = "Server mode is still ON"
            alert.informativeText = "Turn off before quitting?"
            alert.addButton(withTitle: "Turn Off & Quit")
            alert.addButton(withTitle: "Quit Anyway")
            alert.addButton(withTitle: "Cancel")
            alert.alertStyle = .warning

            let response = alert.runModal()
            switch response {
            case .alertFirstButtonReturn:
                manager.toggleServerMode()
                NSApp.terminate(nil)
            case .alertSecondButtonReturn:
                NSApp.terminate(nil)
            default:
                break // Cancel
            }
        } else {
            NSApp.terminate(nil)
        }
    }

    private func checkSudoersSetup() {
        // Test if passwordless sudo works for pmset
        let result = ShellHelper.run("/usr/bin/sudo -n /usr/bin/pmset -g 2>&1")
        if !result.success || result.output.contains("password is required") {
            promptSudoersSetup()
        }
    }

    func promptSudoersSetup() {
        let alert = NSAlert()
        alert.messageText = "ServerMode needs sudo access"
        alert.informativeText = "To toggle sleep settings, ServerMode needs passwordless sudo for pmset, systemsetup, and launchctl.\n\nThis will run a one-time setup in Terminal. You'll be asked for your admin password once."
        alert.addButton(withTitle: "Set Up Now")
        alert.addButton(withTitle: "Later")
        alert.alertStyle = .informational

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            runSudoersSetup()
        }
    }

    private func runSudoersSetup() {
        let bash = """
        echo 'ServerMode — Setting up sudo access...' && \
        printf '%s\\n' \
        '%admin ALL=(ALL) NOPASSWD: /usr/bin/pmset' \
        '%admin ALL=(ALL) NOPASSWD: /usr/sbin/systemsetup' \
        '%admin ALL=(ALL) NOPASSWD: /bin/launchctl' \
        '%admin ALL=(ALL) NOPASSWD: /System/Library/CoreServices/RemoteManagement/ARDAgent.app/Contents/Resources/kickstart' \
        | sudo tee /etc/sudoers.d/servermode > /dev/null && \
        sudo chmod 440 /etc/sudoers.d/servermode && \
        echo '' && echo 'Done! You can close this window.' || echo 'Setup failed.'
        """

        let escaped = bash.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")

        let script = "tell application \"Terminal\"\nactivate\ndo script \"\(escaped)\"\nend tell"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        try? process.run()
    }
}
