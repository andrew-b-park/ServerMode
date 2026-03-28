import SwiftUI

struct PopoverView: View {
    @Bindable var manager: ServerModeManager
    var quitAction: () -> Void
    var sudoSetupAction: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            // Primary Toggle Card
            serverModeCard
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 8)

            // Status Cards
            statusCards
                .padding(.horizontal, 12)
                .padding(.bottom, 8)

            // Error / sudo setup prompt
            if manager.needsSudoSetup {
                Button(action: {
                    sudoSetupAction?()
                    manager.needsSudoSetup = false
                    manager.errorMessage = nil
                }) {
                    HStack {
                        Text("Sudo access needed — tap to set up")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 12)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.yellow.opacity(0.1)))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            } else if let error = manager.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.yellow)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
            }

            // Services
            servicesSection
                .padding(.horizontal, 12)
                .padding(.bottom, 8)

            Divider()
                .padding(.horizontal, 12)

            // Quit
            Button(action: quitAction) {
                Text("Quit ServerMode")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .padding(.vertical, 8)
        }
        .frame(width: 300)
    }

    // MARK: - Primary Toggle

    private var serverModeCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("Server Mode")
                    .font(.system(size: 15, weight: .bold))
                Text(manager.uptimeString)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { manager.isServerModeOn },
                set: { _ in manager.toggleServerMode() }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(manager.isServerModeOn
                    ? Color(red: 0.04, green: 0.18, blue: 0.04)
                    : Color(NSColor.controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(manager.isServerModeOn
                    ? Color.green.opacity(0.25)
                    : Color(NSColor.separatorColor), lineWidth: 1)
        )
    }

    // MARK: - Status Cards

    private var statusCards: some View {
        HStack(spacing: 6) {
            statusCard(
                title: "Tailscale",
                value: manager.tailscaleStatus,
                valueColor: manager.tailscaleStatus == "Connected" ? .green : .red
            )
            batteryCard
        }
    }

    private func statusCard(title: String, value: String, valueColor: Color) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text(value)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(valueColor)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(NSColor.controlBackgroundColor)))
    }

    private var batteryCard: some View {
        VStack(spacing: 4) {
            Text("Battery")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text("\(manager.batteryPercent) / \(manager.batteryLimit)")
                .font(.system(size: 13, weight: .semibold))
            Text("current / limit")
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(NSColor.controlBackgroundColor)))
    }

    // MARK: - Services

    private var servicesSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("SERVICES")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
                .padding(.bottom, 6)

            VStack(spacing: 0) {
                // Screen Sharing & Remote Login — read-only, click opens Settings
                statusRow(name: "Screen Sharing", isOn: manager.isScreenSharingOn) {
                    manager.openSharingSettings()
                }
                Divider()
                statusRow(name: "Remote Login (SSH)", isOn: manager.isRemoteLoginOn) {
                    manager.openSharingSettings()
                }
                Divider()
                // Caffeinate — directly toggleable
                toggleRow(name: "Caffeinate", isOn: manager.isCaffeinateRunning) {
                    manager.toggleCaffeinate()
                }
            }
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(NSColor.controlBackgroundColor)))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private func statusRow(name: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(name)
                    .font(.system(size: 13))
                Spacer()
                Text(isOn ? "On" : "Off")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isOn ? .green : .secondary)
                Image(systemName: "arrow.up.forward.app")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func toggleRow(name: String, isOn: Bool, action: @escaping () -> Void) -> some View {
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
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
