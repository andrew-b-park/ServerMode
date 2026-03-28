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
        popover.contentSize = NSSize(width: 300, height: 400)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(
            rootView: PopoverView(manager: manager, quitAction: { [weak self] in
                self?.handleQuit()
            })
        )

        // Observe manager state to update icon
        startObserving()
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

        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let image = NSImage(systemSymbolName: "server.rack", accessibilityDescription: "ServerMode")?.withSymbolConfiguration(config)
        button.image = image

        let state = manager.menuBarState
        let label: String
        let color: NSColor

        switch state {
        case .on:
            label = " ON"
            color = NSColor(red: 0.133, green: 0.773, blue: 0.369, alpha: 1) // #22c55e
        case .off:
            label = " OFF"
            color = NSColor(red: 0.937, green: 0.267, blue: 0.267, alpha: 1) // #ef4444
        case .error:
            label = " ERR"
            color = NSColor(red: 0.918, green: 0.702, blue: 0.031, alpha: 1) // #eab308
        }

        let attributed = NSMutableAttributedString()
        if let attachment = button.image {
            attachment.isTemplate = true
        }
        let textAttrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: color,
            .font: NSFont.systemFont(ofSize: 12, weight: .bold)
        ]
        attributed.append(NSAttributedString(string: label, attributes: textAttrs))
        button.attributedTitle = attributed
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
}
