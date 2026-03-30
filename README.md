# ServerMode

A macOS menu bar app that turns your MacBook into an always-on server with one click.

ServerMode is a master switch that controls sleep prevention, Tailscale VPN, Remote Management, SSH, and Caffeinate -- all from a single toggle in your menu bar.

## What it does

**Server Mode ON** enables all of:
- **Prevent Sleep** -- disables macOS sleep via `pmset`
- **Tailscale** -- connects the VPN (`tailscale up`)
- **Remote Management** -- activates ARDAgent for screen sharing and remote control
- **Remote Login (SSH)** -- enables the SSH daemon
- **Caffeinate** -- runs `caffeinate -s` as a safety net against forced sleep on Apple Silicon

**Server Mode OFF** turns everything off.

Each service can also be toggled individually. Turning off any single service while Server Mode is active will turn off the Server Mode indicator (since not all services are running).

## Requirements

- macOS 14+ (Sonoma or later)
- Apple Silicon (M-series)
- [Tailscale](https://tailscale.com) installed (optional -- app works without it but Server Mode won't show as fully active)

## Install

### Build from source

```bash
git clone https://github.com/andrew-b-park/ServerMode.git
cd ServerMode
./bundle.sh
cp -r ServerMode.app /Applications/
```

### Copy from another Mac

If copying `ServerMode.app` from another Mac (AirDrop, USB, etc.), macOS will block it as "damaged" because it's unsigned. Run this on the target Mac:

```bash
xattr -cr /Applications/ServerMode.app
```

### First launch

The app will prompt for your admin password to set up passwordless sudo rules for `pmset`, `launchctl`, and `kickstart`. This is a one-time setup.

To auto-start on login: System Settings > General > Login Items > add ServerMode.

## Build

Requires Xcode Command Line Tools (`xcode-select --install`).

```bash
./bundle.sh          # Build and create ServerMode.app
./run.sh             # Build and run directly
```

## Uninstall

Click **Uninstall** in the app's popover menu. This turns off all active services, removes the sudo rules, and quits the app. Then delete `ServerMode.app` from `/Applications/`.

Or manually:
```bash
sudo rm /etc/sudoers.d/servermode
rm -rf /Applications/ServerMode.app
```

## How it works

ServerMode is an AppKit menu bar app with a SwiftUI popover. It controls macOS system services via shell commands:

| Service | Toggle method |
|---------|--------------|
| Prevent Sleep | `sudo pmset -a disablesleep 1/0` |
| Tailscale | `tailscale up/down` |
| Remote Management | `sudo kickstart -activate/-deactivate` |
| Screen Sharing | `sudo launchctl load/unload` screensharing plist |
| Remote Login (SSH) | `sudo launchctl load/unload` ssh plist |
| Caffeinate | Direct `Process` launch of `/usr/bin/caffeinate -s` |

The app polls system state every 5 seconds and updates the menu bar icon every 0.5 seconds.

## Project structure

```
ServerMode/
  Package.swift              # Swift Package Manager config
  Sources/ServerMode/
    ServerModeApp.swift      # App entry point
    AppDelegate.swift        # Menu bar icon, popover, setup/uninstall
    ServerModeManager.swift  # State detection, toggles, polling
    PopoverView.swift        # SwiftUI dashboard UI
    ShellHelper.swift        # Shell command wrapper
  Assets/
    AppIcon.icns             # App icon
  bundle.sh                  # Build + create .app bundle
  setup.sh                   # Standalone sudoers setup script
  run.sh                     # Build + run
```

## License

MIT
