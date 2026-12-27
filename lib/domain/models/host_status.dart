enum HostStatus {
  conflict(
    code: 0,
    label: 'IP CONFLICT',
    description: 'Multiple MAC addresses claiming the same IP address',
  ),
  online(
    code: 1,
    label: 'ONLINE',
    description: 'Responded to both L2 ARP and L3 ICMP probes',
  ),
  arpOnly(
    code: 2,
    label: 'ARP ONLY',
    description: 'Present in L2 ARP cache (ICMP blocked/firewalled)',
  ),
  icmpOnly(
    code: 3,
    label: 'ICMP ONLY',
    description: 'Responded to L3 ping (routed or local interface)',
  ),
  stale(
    code: 4,
    label: 'STALE',
    description: 'Previously discovered, no response in latest sweep',
  );

  const HostStatus({
    required this.code,
    required this.label,
    required this.description,
  });

  final int code;
  final String label;
  final String description;

  static HostStatus fromCode(int code) {
    return HostStatus.values.firstWhere(
      (s) => s.code == code,
      orElse: () => HostStatus.online,
    );
  }
}
