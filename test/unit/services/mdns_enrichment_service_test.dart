import 'dart:typed_data';

import 'package:arp_scout/data/services/database/arp_database_service.dart';
import 'package:arp_scout/data/services/scanner/mdns_enrichment_service.dart';
import 'package:arp_scout/domain/models/arp_filter.dart';
import 'package:arp_scout/domain/models/arp_host_record.dart';
import 'package:arp_scout/domain/models/host_status.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> _encodeName(String fqdn) {
  final out = <int>[];
  for (final label in fqdn.split('.').where((s) => s.isNotEmpty)) {
    final bytes = label.codeUnits;
    out.add(bytes.length);
    out.addAll(bytes);
  }
  out.add(0);
  return out;
}

Uint8List _buildMdnsPacket({
  required String hostFqdn,
  required List<int> ipv4,
  required String serviceFqdn,
  required String instanceFqdn,
}) {
  final bytes = <int>[
    // DNS Header: id=0, flags=0x8400 (response), qd=0, an=3, ns=0, ar=0
    0x00, 0x00, 0x84, 0x00,
    0x00, 0x00, 0x00, 0x03,
    0x00, 0x00, 0x00, 0x00,
  ];

  // 1. PTR record: serviceFqdn -> instanceFqdn
  final ptrRdata = _encodeName(instanceFqdn);
  bytes
    ..addAll(_encodeName(serviceFqdn))
    ..addAll([0x00, 0x0C, 0x00, 0x01, 0x00, 0x00, 0x00, 0x78])
    ..addAll([ptrRdata.length >> 8, ptrRdata.length & 0xFF])
    ..addAll(ptrRdata);

  // 2. SRV record: instanceFqdn -> hostFqdn (port 5568)
  final targetName = _encodeName(hostFqdn);
  final srvRdata = <int>[0, 0, 0, 0, 0x15, 0xC0, ...targetName];
  bytes
    ..addAll(_encodeName(instanceFqdn))
    ..addAll([0x00, 0x21, 0x00, 0x01, 0x00, 0x00, 0x00, 0x78])
    ..addAll([srvRdata.length >> 8, srvRdata.length & 0xFF])
    ..addAll(srvRdata);

  // 3. A record: hostFqdn -> ipv4
  bytes
    ..addAll(_encodeName(hostFqdn))
    ..addAll([0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x00, 0x78])
    ..addAll([0x00, 0x04])
    ..addAll(ipv4);

  return Uint8List.fromList(bytes);
}

void main() {
  group('MdnsEnrichmentService', () {
    test('parses PTR, SRV, and A records into IP hostnames and services', () {
      final sacnPacket = _buildMdnsPacket(
        hostFqdn: 'foh-console.local',
        ipv4: [192, 168, 10, 50],
        serviceFqdn: '_sacn._udp.local',
        instanceFqdn: 'FOH-MA3._sacn._udp.local',
      );
      final sshPacket = _buildMdnsPacket(
        hostFqdn: 'foh-console.local',
        ipv4: [192, 168, 10, 50],
        serviceFqdn: '_ssh._tcp.local',
        instanceFqdn: 'FOH-MA3._ssh._tcp.local',
      );

      final parsed = MdnsEnrichmentService.parsePackets([sacnPacket, sshPacket]);
      expect(parsed.containsKey('192.168.10.50'), isTrue);
      final info = parsed['192.168.10.50']!;
      expect(info.hostname, 'foh-console.local');
      expect(info.services, ['_sacn._udp', '_ssh._tcp']);
    });

    test('maps friendly service labels for ProAV and network protocols', () {
      expect(MdnsEnrichmentService.friendlyServiceLabel('_sacn._udp'), 'sACN');
      expect(
        MdnsEnrichmentService.friendlyServiceLabel('_artnet._udp'),
        'Art-Net',
      );
      expect(
        MdnsEnrichmentService.friendlyServiceLabel('_netaudio-arc._udp'),
        'Dante',
      );
      expect(MdnsEnrichmentService.friendlyServiceLabel('_ssh._tcp'), 'SSH');
    });

    test('persists mDNS hostnames and service badges in ArpDatabaseService', () {
      final db = ArpDatabaseService();
      addTearDown(db.close);

      final now = DateTime.now().millisecondsSinceEpoch;
      db.upsertBatch([
        ArpHostRecord(
          ipAddress: '192.168.10.50',
          ipNumeric: ArpHostRecord.ipv4ToInt('192.168.10.50'),
          macAddress: '00:50:56:AA:BB:50',
          vendor: 'VMware, Inc.',
          subnet: '192.168.10.0/24',
          interfaceName: 'eth0',
          status: HostStatus.online,
          discoveryMethod: 'ARP + ICMP',
          firstSeenMs: now,
          lastSeenMs: now,
        ),
      ]);

      final updated = db.applyMdnsEnrichment({
        '192.168.10.50': const MdnsHostInfo(
          hostname: 'foh-console.local',
          services: ['_sacn._udp', '_artnet._udp'],
        ),
      });

      expect(updated, 1);
      final hosts = db.queryHosts(filter: const ArpFilterCriteria());
      expect(hosts.length, 1);
      expect(hosts.first.hostname, 'foh-console.local');
      expect(hosts.first.mdnsServices, ['_artnet._udp', '_sacn._udp']);
    });
  });
}
