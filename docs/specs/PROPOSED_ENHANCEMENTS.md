# ARP & Subnet Scout — Proposed Enhancements & Suite Integrations

---

## Issue 1: Real-Time RFC 5424 Syslog Alerting on IP Conflicts

### Summary
Add an optional **Syslog Forwarder** setting to emit RFC 5424 UDP Syslog messages (`127.0.0.1:514` / `5140`) whenever the Conflict Engine detects an `IP CONFLICT` or a new rogue MAC address during Watch Mode.

### Motivation
During continuous 15-second Watch Mode sweeps, forwarding IP collision events directly to **Syslog Server** ensures transient conflicts are recorded chronologically alongside switch DHCP snooping and link logs.

### Proposed Implementation
- Add a lightweight UDP Syslog emitter formatting RFC 5424 messages (`app-name: arp-scout`, severity `Critical` for IP conflicts, `Notice` for newly discovered hosts).
- Configurable target IP and port in toolbar/settings (disabled by default).

### Acceptance Criteria
- [ ] Triggering an IP conflict (live or via the conflict test injector) sends a valid RFC 5424 Syslog packet when enabled.
- [ ] `Syslog-Server` receives and resolves the competing MAC addresses via `network_suite_shared`.

---

## Issue 2: Passive mDNS / Zeroconf Hostname Enrichment

### Summary
Listen for multicast DNS (`224.0.0.251:5353`) announcements during subnet sweeps to populate hostnames and advertised service types (e.g., `_sacn._udp`, `_artnet._udp`, `_netaudio-arc._udp`, `_ssh._tcp`) for discovered IP/MAC entries.

### Motivation
On unmanaged switches or isolated VLANs without local DNS servers, lighting consoles, media servers, and ProAV endpoints still broadcast their hostnames via mDNS/Bonjour. Enriching ARP table rows with mDNS names makes device identification immediate.

### Acceptance Criteria
- [ ] Discovered mDNS A/PTR/SRV records map hostnames and service badges onto matching IP records in the SQLite table.
