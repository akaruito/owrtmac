<div align="center">
  <img src="Resources/AppIcon.png" width="140" alt="OWRTMac app icon">

  <h1>OWRTMac</h1>
  <p><strong>A native macOS client for OpenWrt.</strong></p>
  <p>Manage your routers, inspect their status, and open an SSH terminal — all from one Mac app.</p>
  <p><a href="#getting-started">Getting started</a> · <a href="#features">Features</a> · <a href="#security">Security</a> · <a href="#contributing">Contributing</a> · <a href="#license">License</a></p>
</div>

---

OWRTMac brings frequently used OpenWrt and LuCI controls into a SwiftUI interface. Save multiple routers, switch between them from the devices screen, and navigate their settings through a native sidebar.

> **Work in progress:** OWRTMac does not yet cover every LuCI page or option. Available features also depend on the packages and permissions configured on your router.

## Features

| Area | What you can do |
| --- | --- |
| **Devices** | Save multiple routers, search and sort the list, and connect over HTTPS or HTTP. |
| **System** | Inspect system information, logs and processes; manage startup services, SSH access, scheduled tasks, packages, and reboot. |
| **Network** | View interfaces and wireless networks, manage DHCP servers and leases, configure firewall rules, and run diagnostics. |
| **Services** | Discover applications exposed in the LuCI menu, manage their associated services, and edit UCI configuration in a native interface. Dedicated controls are available for UPnP and SQM when installed. |
| **VPN** | View WireGuard interfaces and peer status, and discover VPN applications exposed by LuCI. |
| **Statistics** | View live resource and network traffic data. Traffic history is kept only while the screen is open. |
| **Terminal** | Connect through an integrated SSH terminal powered by the system OpenSSH client and [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm). |

The app follows the system appearance by default, with light and dark options. English and Russian can be selected in settings; Russian translation is currently incomplete. On macOS 26 and later, supported toolbar controls use Liquid Glass.

## Getting started

### Requirements

- macOS 13 or later.
- Xcode with the macOS 26 SDK and a Swift 6 toolchain to build the app.
- An OpenWrt router with `rpcd` and a web server exposing the `/ubus` endpoint. LuCI and additional router packages are required for some features.
- An account with permission to use the corresponding ubus methods and files. For example, the overview requires `system.board`, `system.info`, and `network.interface.dump`.

The exact RPC methods and permissions vary by router, OpenWrt version, and installed packages. Some package and log operations also require `cgi-io` and appropriate LuCI access rules.

### Build and run

Clone the repository and run the development script:

```sh
git clone https://github.com/akaruito/owrtmac.git
cd owrtmac
./scripts/run.sh
```

The script builds an app bundle under `.build` and opens it. It uses SwiftPM's native build system so SwiftTerm can be built without Xcode's optional Metal Toolchain. SwiftPM currently deprecates this build-system option; future toolchains may require the Metal Toolchain instead.

### Connect a router

1. On the devices screen, select **+** and enter a name, router address, username, and password.
2. Select **Save & Connect**, or save the device and select its tile later.
3. Use the device's context menu to edit or remove it. Application settings are available from the gear button or the macOS application menu.

Use a full address such as `https://192.168.1.1`. If the router uses an untrusted HTTPS certificate, verify its SHA-256 fingerprint through a trusted channel before accepting it.

## Security

- **Credentials:** router passwords are stored in macOS Keychain. Device names, addresses, usernames, and saved certificate trust decisions are stored in user defaults. Session tokens remain in memory.
- **Certificates:** an untrusted HTTPS certificate can be trusted for the current connection or saved for its exact host and port. Saved trust can be reviewed and removed in **Settings → Security**. When a device is deleted, its saved trust is removed unless another saved device uses the same HTTPS host and port.
- **HTTP:** HTTP does not encrypt credentials or router data. OWRTMac warns before connecting and can block new HTTP connections in **Settings → Security**.
- **SSH:** host keys are checked by OpenSSH separately from HTTPS certificates. SSH uses the Mac's keys and agent, or a password entered in the terminal; the saved LuCI password is not passed to SSH.
- **Configuration:** supported UCI changes use a confirmation window and automatic rollback. Some actions, including package changes and scheduled-task edits, take effect immediately and cannot be rolled back automatically.

## Contributing

Bug reports, ideas, and contributions are welcome. Check the [open issues](https://github.com/akaruito/owrtmac/issues) before opening a new one, and include your macOS version, OpenWrt version, and relevant error message when reporting a problem. Remove passwords, session tokens, and other sensitive information from logs and screenshots.

## License

OWRTMac is available under the [MIT License](LICENSE).
