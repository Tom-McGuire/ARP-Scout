# ARP & Subnet Scout

<p align="center">
  <img src="assets/icons/app_icon.png" width="128" height="128" alt="ARP & Subnet Scout Icon" />
</p>

When a workstation drops off the LAN, a printer intermittently refuses connections, or a freshly plugged-in controller takes down a VLAN, you need to **find duplicate IP conflict Windows**, macOS, and Linux issues before users start filing tickets. **ARP & Subnet Scout** lets network engineers, sysadmins, and ProAV technicians **detect rogue static IP ARP cache** collisions in real time and **scan subnet MAC vendors offline**—without installing drivers, packet capture libraries, or cloud agents.

<p align="center">
  <img src="docs/images/arp-scout-conflict.png" alt="ARP & Subnet Scout showing a subnet sweep with an active IP CONFLICT warning banner, OUI vendor tags, and the 3-mode detail inspector" />
</p>

📖 **Full Documentation:** Read the illustrated [**User Manual (`USER_MANUAL.pdf`)**](USER_MANUAL.pdf) for step-by-step workflows, Watch Mode setup, Syslog alerting, and CLI automation.

---

## Download & Installation

**Zero external runtime dependencies:** ARP & Subnet Scout uses your operating system's native ICMP ping and kernel ARP cache (`arp -a` / `ip neigh`) out of the box—no WinPcap/Npcap, Java, or Python required. *(Optional: if `tcpdump` or `tshark` is installed, ARP & Subnet Scout can also passively surface STP Root Bridge and IGMP Querier badges.)*

### Option 1: Install via Scout Launcher (Recommended)
[**Scout Launcher**](https://github.com/Tom-McGuire/Net-App-Launcher) is the unified hub for the Network Scout suite. It downloads, updates, and launches ARP & Subnet Scout alongside companion tools with shared device inventory and adapter selection:
- ➡️ [**Download Scout Launcher Releases**](https://github.com/Tom-McGuire/Net-App-Launcher/releases)
- 🔗 [**Scout Launcher Repository**](https://github.com/Tom-McGuire/Net-App-Launcher)

### Option 2: Standalone Release Downloads
Grab pre-built desktop archives (including the `arp_scout_cli` headless worker) for **Windows (x64)**, **macOS**, and **Linux (x64)**:
- ➡️ [**Download ARP & Subnet Scout Releases**](https://github.com/Tom-McGuire/ARP-Scout/releases)

> **Note on Windows / macOS Security Prompts**
> These tools are free and independent projects and are not yet code-signed with expensive commercial certificates:
> - **Windows**: If SmartScreen appears, click **"More info"** → **"Run anyway"**.
> - **macOS**: Right-click the `.app` file, select **Open**, and confirm the prompt (or run `xattr -c arp_scout.app` in Terminal).

---

## Key Features

- **Real-Time Duplicate IP Conflict Engine**: Tracks IP-to-MAC mappings across consecutive sweeps. When two physical MAC addresses claim the same IPv4 address, ARP & Subnet Scout immediately flags an **`IP CONFLICT`**, merges competing MACs, raises a global warning banner, and lets you isolate conflicts in one click.
- **Rapid L2/L3 Subnet Discovery**: Runs concurrent ICMP sweeps across CIDRs (`/24`, `/26`), hyphen ranges (`192.168.1.1-50`), or multi-range targets to populate the OS ARP cache, measure RTT latency, and fingerprint hosts via TTL.
- **Offline IEEE OUI Hardware Identification**: Built-in offline OUI database identifies enterprise and ProAV hardware (Cisco, Arista, Juniper, Ubiquiti, Netgear, MikroTik, VMware, Proxmox, Dell, Synology, Raspberry Pi, Espressif, etc.), VRRP/HSRP virtual router MACs, and Locally Administered / Randomized MACs (LAA).
- **Web UI Port Probing & mDNS Enrichment**: Automatically discovers open management ports (`80`, `443`, `8080–8085`) with one-click browser launch, plus passive `.local` hostname and ProAV service discovery (Dante, sACN, Art-Net, NDI, SSH).
- **3-Mode Detail Inspector**:
  - *Summary & Conflict Breakdown*: Side-by-side cards for competing MACs, vendors, L2 roles, and open web ports.
  - *ARP Frame Hex Inspector*: 16-byte canonical Hex + ASCII dump of synthetic Ethernet II + ARP reply frames.
  - *CLI & Raw ARP*: Ready-to-copy CLI commands and raw OS ARP cache output.
- **Watch Mode & Syslog Alerts**: Continuous 15-second monitoring with automatic alerting to the shared Network Suite Syslog database (for Syslog Scout) or a remote RFC 5424 Syslog server.
- **Headless CLI (`arp_scout_cli`)**: Scriptable `sweep`, `arp-cache`, `conflicts`, `probe-web`, and `export` commands with `--json` output and `--connect` live GUI control.
- **CSV / JSON Import & Export**: Full export and conflict-preserving CSV import, plus dark and light themes synced across the Network Suite.

---

## Building from Source

### Prerequisites
- Flutter SDK (3.24+ / Dart 3.5+)
- Windows 10/11 (Visual Studio 2022 C++ tools), macOS (Xcode), or Linux (`clang`, `cmake`, `ninja-build`, `libgtk-3-dev`, `libsqlite3-dev`)

```bash
# Install dependencies
flutter pub get

# Run in debug mode (windows | linux | macos)
flutter run -d linux

# Run static analysis and unit/widget tests
flutter analyze
flutter test

# Build the headless CLI bundle
dart build cli -t bin/arp_scout_cli.dart -o build/cli_bundle
```

---

## License

MIT License.
