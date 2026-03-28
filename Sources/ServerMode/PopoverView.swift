import SwiftUI

struct PopoverView: View {
    @Bindable var manager: ServerModeManager
    var quitAction: () -> Void
    var setupAction: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Server Mode header
            HStack {
                Text("Server Mode")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Toggle("", isOn: Binding(
                    get: { manager.isServerModeOn },
                    set: { _ in manager.toggleServerMode() }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 4)

            Text(manager.isServerModeOn ? "All services active" : "Toggle to enable all services")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.bottom, 10)

            if let error = manager.errorMessage {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 6)
            }

            Divider().padding(.horizontal, 8)

            // Status
            sectionHeader("Status")

            // Tailscale — clickable when stopped
            if manager.tailscaleStatus == "Stopped" || manager.tailscaleStatus == "Disconnected" {
                Button(action: { manager.openTailscale() }) {
                    HStack {
                        Text("Tailscale")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(manager.tailscaleStatus)
                            .font(.system(size: 13))
                            .foregroundStyle(manager.tailscaleStatus == "Stopped" ? .orange : .red)
                        Image(systemName: "arrow.up.forward")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
            } else {
                statusRow("Tailscale", value: manager.tailscaleStatus, color: .green)
            }

            statusRow("Battery", value: "\(manager.batteryPercent) / \(manager.batteryLimit)")

            Divider().padding(.horizontal, 8)

            // Services
            sectionHeader("Services")

            serviceRow("Prevent Sleep", isOn: manager.isPmsetSleepDisabled) {
                manager.togglePmset()
            }

            Text(manager.uptimeString)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .padding(.leading, 14)
                .padding(.bottom, 2)

            serviceRow("Remote Management", isOn: manager.isRemoteManagementOn) {
                manager.toggleRemoteManagement()
            }
            .disabled(manager.isRemoteManagementToggling)

            Text("macOS will ask to confirm")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .padding(.leading, 14)
                .padding(.bottom, 2)

            // Screen Sharing — locked when RM is on, toggleable when off
            if manager.isRemoteManagementOn {
                lockedServiceRow("Screen Sharing")
            } else {
                serviceRow("Screen Sharing", isOn: manager.isScreenSharingOn) {
                    manager.toggleScreenSharing()
                }
            }

            serviceRow("Remote Login (SSH)", isOn: manager.isRemoteLoginOn) {
                manager.toggleRemoteLogin()
            }
            serviceRow("Caffeinate", isOn: manager.isCaffeinateRunning) {
                manager.toggleCaffeinate()
            }

            Divider().padding(.horizontal, 8)

            HStack {
                Button(action: quitAction) {
                    Text("Quit")
                        .font(.system(size: 13))
                }
                .buttonStyle(.plain)

                Spacer()

                Button(action: { setupAction?() }) {
                    Text(manager.needsSudoSetup ? "Setup" : "Uninstall")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .frame(width: 260)
        .padding(.bottom, 4)
    }

    // MARK: - Components

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 4)
    }

    private func statusRow(_ label: String, value: String, color: Color = .primary) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 13))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }

    private func lockedServiceRow(_ name: String) -> some View {
        HStack {
            Text(name)
                .font(.system(size: 13))
                .opacity(0.5)
            Spacer()
            Toggle("", isOn: .constant(true))
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
                .disabled(true)
                .opacity(0.5)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 3)
    }

    private func serviceRow(_ name: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            Text(name)
                .font(.system(size: 13))
            Spacer()
            Toggle("", isOn: Binding(
                get: { isOn },
                set: { _ in action() }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 3)
    }

}
