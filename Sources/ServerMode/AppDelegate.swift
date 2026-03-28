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
            })
        )

        // Observe manager state to update icon
        startObserving()

        // First-launch setup — one combined prompt
        if !isSetupComplete() {
            showFirstLaunchSetup()
        }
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

    // MARK: - First Launch Setup

    private func isSetupComplete() -> Bool {
        UserDefaults.standard.bool(forKey: "setupComplete")
    }

    private func showFirstLaunchSetup() {
        let alert = NSAlert()
        alert.messageText = "Welcome to ServerMode"
        alert.informativeText = """
        ServerMode needs two things to work:

        1. Sudo access — for pmset, systemsetup, launchctl, and Screen Sharing controls. Clicking "Set Up" will open Terminal to configure this (requires your admin password once).

        2. Full Disk Access — needed for toggling Remote Login (SSH). After the sudo setup, go to:
        System Settings > Privacy & Security > Full Disk Access
        and add ServerMode.

        You only need to do this once.
        """
        alert.addButton(withTitle: "Set Up Now")
        alert.addButton(withTitle: "Later")
        alert.alertStyle = .informational

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            runSudoersSetup()

            // After sudo setup, open Full Disk Access settings
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                    NSWorkspace.shared.open(url)
                }
            }

            UserDefaults.standard.set(true, forKey: "setupComplete")
        }
    }

    private func runSudoersSetup() {
        // Use "do shell script ... with administrator privileges" for native macOS password dialog
        let sudoersContent = [
            "%admin ALL=(ALL) NOPASSWD: /usr/bin/pmset",
            "%admin ALL=(ALL) NOPASSWD: /usr/sbin/systemsetup",
            "%admin ALL=(ALL) NOPASSWD: /bin/launchctl",
            "%admin ALL=(ALL) NOPASSWD: /System/Library/CoreServices/RemoteManagement/ARDAgent.app/Contents/Resources/kickstart"
        ].joined(separator: "\\n")

        let shellCmd = "printf '\(sudoersContent)\\n' > /etc/sudoers.d/servermode && chmod 440 /etc/sudoers.d/servermode"
        let script = "do shell script \"\(shellCmd)\" with administrator privileges"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]

        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus == 0 {
                manager.refreshState()
            }
        } catch {
            manager.errorMessage = "Setup failed"
        }
    }
}
