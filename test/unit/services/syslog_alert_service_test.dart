import 'dart:convert';

import 'package:arp_scout/data/services/syslog/syslog_alert_service.dart';
import 'package:arp_scout/domain/models/syslog_alert_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_suite_shared/network_suite_shared.dart';

void main() {
  group('SyslogAlertConfig', () {
    test('defaults to shared_logs.db with remote UDP disabled', () {
      const cfg = SyslogAlertConfig();
      expect(cfg.enabled, isFalse);
      expect(cfg.writeToSharedDatabase, isTrue);
      expect(cfg.forwardViaUdp, isFalse);
      expect(cfg.hasAnyDestination, isTrue);
      expect(cfg.destinationSummary, 'shared_logs.db');
    });

    test('destinationSummary combines shared DB and remote UDP when both enabled', () {
      const cfg = SyslogAlertConfig(
        enabled: true,
        writeToSharedDatabase: true,
        forwardViaUdp: true,
        targetHost: '192.168.10.200',
        targetPort: 5514,
      );
      expect(cfg.destinationSummary, 'shared_logs.db + 192.168.10.200:5514');
    });
  });

  group('SyslogAlertService', () {
    test('formatRfc5424 produces valid RFC 5424 frame and sanitizes fields', () {
      const cfg = SyslogAlertConfig(
        enabled: true,
        sourceHostname: 'my host',
        appName: 'arp-scout',
        facility: 16,
      );
      final ts = DateTime.utc(2026, 11, 30, 19, 0, 0);
      final frame = SyslogAlertService.formatRfc5424(
        config: cfg,
        severity: SyslogSeverity.critical,
        msgId: 'IP CONFLICT',
        message: 'Line 1\nLine 2',
        timestamp: ts,
      );

      // PRI = 16 * 8 + 2 = 130
      expect(
        frame,
        '<130>1 2026-11-30T19:00:00.000Z my-host arp-scout - IP-CONFLICT - Line 1 Line 2',
      );
    });

    test('sendAlert writes directly to SharedLogDatabase by default', () async {
      final sharedLogDb = SharedLogDatabase(customPath: ':memory:');
      await sharedLogDb.init();
      addTearDown(sharedLogDb.close);

      final service = SyslogAlertService(sharedLogDatabase: sharedLogDb);
      const cfg = SyslogAlertConfig(enabled: true);

      final ok = await service.sendAlert(
        config: cfg,
        severity: SyslogSeverity.critical,
        msgId: 'IP_CONFLICT',
        sourceIp: '192.168.10.25',
        sourceMac: 'b8-27-eb-99-88-77',
        message: 'IP CONFLICT on 192.168.10.25',
      );

      expect(ok, isTrue);
      expect(service.sentCount, 1);
      expect(service.lastError, isNull);

      final events = await sharedLogDb.getRecentEvents(limit: 10);
      expect(events.length, 1);
      expect(events.first.ingestedBy, 'arp-scout');
      expect(events.first.sourceIp, '192.168.10.25');
      expect(events.first.sourceMac, 'B8:27:EB:99:88:77');
      expect(events.first.severity, SyslogSeverity.critical.code);
      expect(events.first.message, '[IP_CONFLICT] IP CONFLICT on 192.168.10.25');
      expect(events.first.rawPayload, startsWith('<130>1 '));
    });

    test('sendAlert also forwards via remote UDP when forwardViaUdp is enabled', () async {
      final sharedLogDb = SharedLogDatabase(customPath: ':memory:');
      await sharedLogDb.init();
      addTearDown(sharedLogDb.close);

      String? sentHost;
      int? sentPort;
      String? sentPayload;

      final service = SyslogAlertService(
        sharedLogDatabase: sharedLogDb,
        customSender: (host, port, bytes) async {
          sentHost = host;
          sentPort = port;
          sentPayload = utf8.decode(bytes);
          return bytes.length;
        },
      );

      const cfg = SyslogAlertConfig(
        enabled: true,
        writeToSharedDatabase: true,
        forwardViaUdp: true,
        targetHost: '10.0.0.50',
        targetPort: 5140,
      );

      final ok = await service.sendAlert(
        config: cfg,
        severity: SyslogSeverity.notice,
        msgId: 'HOST_DISCOVERED',
        sourceIp: '10.0.0.99',
        message: 'New host discovered',
      );

      expect(ok, isTrue);
      expect((await sharedLogDb.getRecentEvents(limit: 10)).length, 1);
      expect(sentHost, '10.0.0.50');
      expect(sentPort, 5140);
      expect(sentPayload, contains('HOST_DISCOVERED'));
    });

    test('sendAlert is a no-op when disabled unless forceWhenDisabled is true', () async {
      final sharedLogDb = SharedLogDatabase(customPath: ':memory:');
      await sharedLogDb.init();
      addTearDown(sharedLogDb.close);

      final service = SyslogAlertService(sharedLogDatabase: sharedLogDb);
      const cfg = SyslogAlertConfig(enabled: false);

      expect(
        await service.sendAlert(
          config: cfg,
          severity: SyslogSeverity.critical,
          msgId: 'IP_CONFLICT',
          message: 'Ignored',
        ),
        isFalse,
      );
      expect(await sharedLogDb.getRecentEvents(limit: 10), isEmpty);

      expect(
        await service.sendAlert(
          config: cfg,
          severity: SyslogSeverity.informational,
          msgId: 'TEST_ALERT',
          message: 'Forced test',
          forceWhenDisabled: true,
        ),
        isTrue,
      );
      expect((await sharedLogDb.getRecentEvents(limit: 10)).length, 1);
    });
  });
}
