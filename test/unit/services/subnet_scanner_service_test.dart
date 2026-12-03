import 'package:arp_scout/data/services/scanner/subnet_scanner_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SubnetScannerService Unit Tests', () {
    test('expandTargetSubnet expands CIDR /24, /30, /31, /32', () {
      final ips30 = SubnetScannerService.expandTargetSubnet('10.0.0.0/30');
      // /30 has 4 IPs: .0 (net), .1, .2, .3 (bcast) -> usable: .1, .2
      expect(ips30, equals(['10.0.0.1', '10.0.0.2']));

      final ips31 = SubnetScannerService.expandTargetSubnet('10.0.0.0/31');
      // RFC 3021 /31 point-to-point: both .0 and .1 usable
      expect(ips31, equals(['10.0.0.0', '10.0.0.1']));

      final ips32 = SubnetScannerService.expandTargetSubnet('10.0.0.42/32');
      expect(ips32, equals(['10.0.0.42']));

      final ips24 = SubnetScannerService.expandTargetSubnet('192.168.1.0/24');
      expect(ips24.length, equals(254));
      expect(ips24.first, equals('192.168.1.1'));
      expect(ips24.last, equals('192.168.1.254'));
    });

    test('expandTargetSubnet handles range syntax with full IP and short octet', () {
      final rangeFull = SubnetScannerService.expandTargetSubnet('192.168.1.10-192.168.1.15');
      expect(rangeFull, equals([
        '192.168.1.10',
        '192.168.1.11',
        '192.168.1.12',
        '192.168.1.13',
        '192.168.1.14',
        '192.168.1.15',
      ]));

      final rangeShort = SubnetScannerService.expandTargetSubnet('192.168.1.50-53');
      expect(rangeShort, equals([
        '192.168.1.50',
        '192.168.1.51',
        '192.168.1.52',
        '192.168.1.53',
      ]));

      // Single IP
      final single = SubnetScannerService.expandTargetSubnet('192.168.1.100');
      expect(single, equals(['192.168.1.100']));

      // Inverted ranges or invalid values return empty
      expect(SubnetScannerService.expandTargetSubnet('192.168.1.50-40'), isEmpty);
      expect(SubnetScannerService.expandTargetSubnet('192.168.1.50-999'), isEmpty);
      expect(SubnetScannerService.expandTargetSubnet('not_an_ip'), isEmpty);
    });

    test('buildCliPreviewCommand sanitizes malicious shell characters', () {
      final safe = SubnetScannerService.buildCliPreviewCommand('192.168.1.0/24; cat /etc/passwd');
      expect(safe.contains('cat /etc/passwd'), isFalse);
      expect(safe.contains('192.168.1.0/24'), isTrue);

      final arpOnly = SubnetScannerService.buildCliPreviewCommand('192.168.1.0/24', arpOnly: true);
      expect(arpOnly, contains('arp'));
    });

    test('parseArpTableOutput handles complex Windows, Unix, and Linux formats', () {
      const sample = '''
Interface: 10.0.0.100 --- 0x5
  Internet Address      Physical Address      Type
  10.0.0.1              00-50-56-aa-bb-cc     dynamic
  10.0.0.2              00-50-56-aa-bb-cd     static
  224.0.0.22            01-00-5e-00-00-16     static
  10.0.0.255            ff-ff-ff-ff-ff-ff     static

? (192.168.1.1) at 0:11:22:33:44:55 on en0 ifscope [ethernet]
? (192.168.1.20) at (incomplete) on en0 ifscope [ethernet]

172.16.0.1 dev wlan0 lladdr 68:d7:9a:11:22:33 REACHABLE
172.16.0.2 dev wlan0  FAILED
''';

      final parsed = SubnetScannerService.parseArpTableOutput(sample);
      expect(parsed.length, equals(4));

      // Windows
      expect(parsed[0].ipAddress, equals('10.0.0.1'));
      expect(parsed[0].macAddress, equals('00:50:56:AA:BB:CC'));
      expect(parsed[0].interfaceIp, equals('10.0.0.100'));
      expect(parsed[1].ipAddress, equals('10.0.0.2'));

      // Unix / macOS
      expect(parsed[2].ipAddress, equals('192.168.1.1'));
      expect(parsed[2].macAddress, equals('00:11:22:33:44:55'));
      expect(parsed[2].interfaceIp, equals('en0'));

      // Linux
      expect(parsed[3].ipAddress, equals('172.16.0.1'));
      expect(parsed[3].macAddress, equals('68:D7:9A:11:22:33'));
      expect(parsed[3].interfaceIp, equals('wlan0'));
    });

    test('parseArpTableOutput preserves .0/.255 hosts on /16 and filters on /24', () {
      const sample = '''
10.0.1.255 dev eth0 lladdr 00:50:56:aa:bb:01 REACHABLE
10.0.2.0 dev eth0 lladdr 00:50:56:aa:bb:02 REACHABLE
10.0.1.10 dev eth0 lladdr 00:50:56:aa:bb:03 REACHABLE
''';
      final wideParsed = SubnetScannerService.parseArpTableOutput(
        sample,
        prefixLength: 16,
      );
      expect(
        wideParsed.map((e) => e.ipAddress),
        containsAll(['10.0.1.255', '10.0.2.0', '10.0.1.10']),
      );

      final slash24Parsed = SubnetScannerService.parseArpTableOutput(
        sample,
        prefixLength: 24,
      );
      expect(slash24Parsed.map((e) => e.ipAddress), equals(['10.0.1.10']));
    });

    test('expandTargetSubnet supports multi-range targets via TargetRangeParser', () {
      final hosts = SubnetScannerService.expandTargetSubnet(
        '10.101.1.0/25 & 10.101.50.0/24 & 10.101.100/23',
      );
      // 126 + 254 + 510 = 890 unique hosts
      expect(hosts.length, equals(890));
      expect(hosts.first, equals('10.101.1.1'));
      expect(hosts.last, equals('10.101.101.254'));

      // Deduplicates overlapping segments
      final deduped = SubnetScannerService.expandTargetSubnet(
        '10.101.1.0/24, 10.101.1.1-50',
      );
      expect(deduped.length, equals(254));

      // Enforces default 2048 cap and reports truncation
      final parsedWide = SubnetScannerService.parseTargetRanges('10.101.0.0/16');
      expect(parsedWide.hosts.length, equals(2048));
      expect(parsedWide.wasTruncated, isTrue);
      expect(parsedWide.totalUncappedCount, equals(65534));

      // Validates multi-range specifications
      expect(
        SubnetScannerService.isValidTargetSpecification(
          '10.101.1.0/25 & 10.101.50.0/24',
        ),
        isTrue,
      );
      expect(
        SubnetScannerService.isValidTargetSpecification(
          '10.101.1.0/25, not-an-ip',
        ),
        isFalse,
      );
    });
  });
}
