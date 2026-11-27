# OWRTMac

A native macOS client for OpenWrt. It displays system and interface information, live resource snapshots, and provides init-script controls through the ubus JSON-RPC interface. Additional LuCI features are still in development.

## Running

Requires macOS 13 or later and Swift 6. Run the following command from the project root to build and open a development app bundle:

```sh
./scripts/run.sh
```

The router must expose `/ubus` through its web server and have `rpcd` installed. The user must have permission to call `system.board`, `system.info`, and `network.interface.dump`; startup management also requires `rc.list` and `rc.init`. Method availability depends on the OpenWrt configuration and rpcd ACLs.

The SSH terminal uses the system OpenSSH client and [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) for terminal emulation. Connect from **System → Terminal** after selecting a router. SSH host keys are checked separately from HTTPS certificates; verify the SSH fingerprint when prompted. Authentication uses your Mac's SSH keys and agent, or a password entered directly in the terminal. The saved LuCI password is not passed to SSH.

The development script selects SwiftPM's native build system so SwiftTerm can be built without Xcode's optional Metal Toolchain. SwiftPM currently deprecates this build-system option; future toolchains may require the Metal Toolchain instead.

For HTTPS, macOS verifies the router's certificate. If verification fails, the app displays the certificate's SHA-256 fingerprint and offers trust for the connection or persistent trust for that certificate, host, and port. Verify the fingerprint through a trusted channel before proceeding. HTTP sends credentials in plain text; use it only on a trusted network. Saved device names, addresses, usernames, and certificate trust decisions are stored in macOS user defaults. Passwords are stored in macOS Keychain; session tokens remain in memory. Use the plus button to add a device. Select a device tile to connect, or use its context menu to edit or delete it.
