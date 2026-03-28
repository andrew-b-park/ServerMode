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
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            updateMenuBarIcon()
            button.action = #selector(togglePopover)
            button.target = self
        }

        // Create popover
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

        // Observe manager state to update icon
        startObserving()

        // Check sudo access and prompt if needed
        if !isSudoersInstalled() {
            manager.needsSudoSetup = true
            showFirstLaunchSetup()
        }
    }

    private var iconTimer: Timer?
    private var lastIconState: ServerModeManager.MenuBarState?

    private func startObserving() {
        // Poll icon state frequently to catch rapid toggles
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

    private var iconCanvasSize: NSSize?

    private func computeIconCanvasSize() {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let filledSize = NSImage(systemSymbolName: "square.2.layers.3d.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)?.size ?? .zero
        let outlineSize = NSImage(systemSymbolName: "square.2.layers.3d", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)?.size ?? .zero
        // Use the larger of the two so both fit without shifting
        iconCanvasSize = NSSize(
            width: max(filledSize.width, outlineSize.width),
            height: max(filledSize.height, outlineSize.height)
        )
    }

    private func updateMenuBarIcon() {
        guard let button = statusItem.button else { return }

        if iconCanvasSize == nil { computeIconCanvasSize() }
        guard let canvas = iconCanvasSize else { return }

        let state = manager.menuBarState
        let symbolName: String
        switch state {
        case .on:
            symbolName = "square.2.layers.3d.fill"
        case .off, .error:
            symbolName = "square.2.layers.3d"
        }

        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        if let original = NSImage(systemSymbolName: symbolName, accessibilityDescription: "ServerMode")?.withSymbolConfiguration(config) {
            // Fixed-size canvas — center the symbol so switching variants doesn't shift
            // No extra padding — match other menu bar icons
            let fixedImage = NSImage(size: canvas, flipped: false) { _ in
                let x = (canvas.width - original.size.width) / 2
                let y = (canvas.height - original.size.height) / 2
                original.draw(in: NSRect(x: x, y: y, width: original.size.width, height: original.size.height))
                return true
            }
            fixedImage.isTemplate = true
            button.image = fixedImage
        }
        // Remove any title to prevent extra spacing
        button.title = ""
        button.imagePosition = .imageOnly
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
            // Refresh after popover renders so it opens instantly
            DispatchQueue.main.async { [weak self] in
                self?.manager.refreshState()
            }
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

    func handleSetupButton() {
        if isSudoersInstalled() {
            // Uninstall
            let alert = NSAlert()
            alert.messageText = "Uninstall sudo access?"
            alert.informativeText = "This will remove the passwordless sudo rules for ServerMode. Toggles will stop working until you set up again."
            alert.addButton(withTitle: "Uninstall")
            alert.addButton(withTitle: "Cancel")
            alert.alertStyle = .warning

            let response = alert.runModal()
            if response == .alertFirstButtonReturn {
                runSudoersUninstall()
                UserDefaults.standard.set(false, forKey: "setupComplete")
                manager.needsSudoSetup = true
                manager.refreshState()
            }
        } else {
            // Install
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

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            runSudoersSetup()
            UserDefaults.standard.set(true, forKey: "setupComplete")
            manager.needsSudoSetup = false
            manager.refreshState()
        }
    }

    private func isSudoersInstalled() -> Bool {
        let result = ShellHelper.run("/usr/bin/sudo -n /usr/bin/pmset -g 2>&1")
        return result.success && !result.output.contains("password is required")
    }

    private func runSudoersSetup() {
        // Write sudoers content to a temp file, then move it with admin privileges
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
            manager.errorMessage = "Setup failed: couldn't write temp file"
            return
        }

        let shellCmd = "cp \(tmpPath) /etc/sudoers.d/servermode && chmod 440 /etc/sudoers.d/servermode && rm -f \(tmpPath)"
        let script = "do shell script \"\(shellCmd)\" with administrator privileges"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]

        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus == 0 {
                manager.refreshState()
            } else {
                manager.errorMessage = "Setup failed"
            }
        } catch {
            manager.errorMessage = "Setup failed"
        }
    }

    private func runSudoersUninstall() {
        let shellCmd = "rm -f /etc/sudoers.d/servermode"
        let script = "do shell script \"\(shellCmd)\" with administrator privileges"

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
