import 'dart:convert';
import 'dart:io';

import 'package:arp_scout/cli/arp_scout_cli_runner.dart';
import 'package:arp_scout/data/services/database/arp_database_service.dart';
import 'package:arp_scout/data/services/ipc/app_launch_arguments.dart';
import 'package:arp_scout/domain/models/arp_host_record.dart';
import 'package:arp_scout/domain/models/host_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_suite_shared/network_suite_shared_core.dart';
import 'package:path/path.dart' as p;

Future<(int exitCode, Map<String, dynamic> envelope)> _runJson(
  ArpScoutCliRunner runner,
  List<String> args,
  StringBuffer out,
) async {
  out.clear();
  final code = await runner.run(['--json', ...args]);
  final decoded = jsonDecode(out.toString().trim()) as Map<String, dynamic>;
  return (code, decoded);
}

void main() {
  group('ArpScoutCliRunner', () {
    test('version and capabilities emit valid SuiteCliEnvelope JSON', () async {
      final out = StringBuffer();
      final err = StringBuffer();
      final runner = ArpScoutCliRunner(
        outSink: out,
        errSink: err,
        hasTerminal: false,
      );

      final (vCode, vEnv) = await _runJson(runner, ['version'], out);
      expect(vCode, SuiteExitCode.ok);
      expect(vEnv['ok'], isTrue);
      expect(vEnv['appId'], 'arp-scout');
      expect(vEnv['command'], 'version');
      expect((vEnv['data'] as Map)['defaultControlPort'], 44102);

      final (cCode, cEnv) = await _runJson(runner, ['capabilities'], out);
      expect(cCode, SuiteExitCode.ok);
      expect(cEnv['ok'], isTrue);
      final commands = ((cEnv['data'] as Map)['commands'] as List)
          .map((e) => (e as Map)['name'] as String)
          .toList();
      expect(
        commands,
        containsAll([
          'sweep',
          'arp-cache',
          'conflicts',
          'probe-web',
          'clear',
          'export',
          'adapters',
          'gui',
        ]),
      );
    });

    test('probe-web detects real loopback HTTP listeners and validates args',
        () async {
      final serverA = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final serverB = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await serverA.close(force: true);
        await serverB.close(force: true);
      });

      final out = StringBuffer();
      final err = StringBuffer();
      final runner = ArpScoutCliRunner(
        outSink: out,
        errSink: err,
        hasTerminal: false,
      );

      // Invalid target -> SuiteExitCode.usageError (2)
      final (badCode, badEnv) = await _runJson(
        runner,
        ['probe-web', '--target', 'not-an-ip'],
        out,
      );
      expect(badCode, SuiteExitCode.usageError);
      expect(badEnv['ok'], isFalse);
      expect((badEnv['error'] as Map)['code'], 'INVALID_TARGET');

      // Valid target with two live loopback HTTP listeners
      final (okCode, okEnv) = await _runJson(
        runner,
        [
          'probe-web',
          '--target',
          '127.0.0.1',
          '--ports',
          '${serverA.port},${serverB.port}',
        ],
        out,
      );
      expect(okCode, SuiteExitCode.ok);
      expect(okEnv['ok'], isTrue);
      final data = okEnv['data'] as Map<String, dynamic>;
      expect(data['openCount'], 2);
      final openPorts = (data['openPorts'] as List)
          .cast<Map<String, dynamic>>()
          .map((e) => e['port'])
          .toList();
      expect(openPorts, containsAll([serverA.port, serverB.port]));
    });

    test('sweep validates subnet, conflicts/export/clear operate on sandboxed DB',
        () async {
      final tempDir = Directory.systemTemp.createTempSync('arp_cli_test_');
      addTearDown(() {
        SuitePaths.resetOverrides();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      SuitePaths.setDataDirOverride(tempDir.path);

      // Seed sandboxed persistent DB with one online host and one conflict host
      final db = ArpDatabaseService.openPersistent();
      final now = DateTime.now().millisecondsSinceEpoch;
      db.upsertBatch([
        ArpHostRecord(
          ipAddress: '192.168.50.10',
          ipNumeric: ArpHostRecord.ipv4ToInt('192.168.50.10'),
          macAddress: '00:50:56:AA:BB:10',
          vendor: 'VMware, Inc.',
          subnet: '192.168.50.0/24',
          interfaceName: 'eth0',
          status: HostStatus.online,
          discoveryMethod: 'ARP + ICMP',
          firstSeenMs: now,
          lastSeenMs: now,
        ),
        ArpHostRecord(
          ipAddress: '192.168.50.20',
          ipNumeric: ArpHostRecord.ipv4ToInt('192.168.50.20'),
          macAddress: '00:50:56:AA:BB:20',
          vendor: 'VMware, Inc.',
          subnet: '192.168.50.0/24',
          interfaceName: 'eth0',
          status: HostStatus.conflict,
          discoveryMethod: 'ARP + ICMP (Conflict)',
          conflictingMacs: const ['00:50:56:AA:BB:20', 'B8:27:EB:99:88:77'],
          firstSeenMs: now,
          lastSeenMs: now,
        ),
      ]);
      db.close();

      final out = StringBuffer();
      final err = StringBuffer();
      final runner = ArpScoutCliRunner(
        outSink: out,
        errSink: err,
        hasTerminal: false,
      );

      // Missing subnet -> usageError (2)
      final (missCode, _) = await _runJson(runner, ['sweep'], out);
      expect(missCode, SuiteExitCode.usageError);

      // Conflicts command returns the seeded conflict host
      final (confCode, confEnv) = await _runJson(runner, ['conflicts'], out);
      expect(confCode, SuiteExitCode.ok);
      expect((confEnv['data'] as Map)['count'], 1);

      // Export CSV
      final csvPath = p.join(tempDir.path, 'out.csv');
      final (expCode, expEnv) = await _runJson(
        runner,
        ['export', '--format', 'csv', '--out', csvPath],
        out,
      );
      expect(expCode, SuiteExitCode.ok);
      expect((expEnv['data'] as Map)['recordCount'], 2);
      expect(File(csvPath).readAsStringSync(), contains('192.168.50.20'));

      // Clear command empties the sandboxed DB
      final (clrCode, _) = await _runJson(runner, ['clear'], out);
      expect(clrCode, SuiteExitCode.ok);

      final (afterCode, afterEnv) = await _runJson(runner, ['conflicts'], out);
      expect(afterCode, SuiteExitCode.ok);
      expect((afterEnv['data'] as Map)['count'], 0);
    });

    test(
      'dual-protocol SuiteControlServer handles --connect HTTP and legacy raw TCP JSON',
      () async {
        Map<String, dynamic>? legacyPayload;
        var cleared = false;

        final server = SuiteControlServer(
          appId: 'arp-scout',
          version: ArpScoutCliRunner.cliVersion,
          port: 0,
          authToken: 'secret-token',
          onLegacyTcpJson: (payload) {
            legacyPayload = payload;
          },
          onStatus: () => {'running': true, 'totalHostCount': 2},
          onResults: () => {
            'hosts': [
              {'ipAddress': '10.0.0.1', 'status': 'ONLINE'},
            ],
          },
          onAction: (action, params) {
            if (action == 'clear') {
              cleared = true;
              return {'cleared': true};
            }
            return {};
          },
        );
        final boundPort = await server.start();
        addTearDown(server.stop);

        final out = StringBuffer();
        final err = StringBuffer();
        final runner = ArpScoutCliRunner(
          outSink: out,
          errSink: err,
          hasTerminal: false,
        );

        // Wrong token -> SuiteExitCode.controlUnreachable (6)
        final (unauthCode, _) = await _runJson(
          runner,
          [
            '--control-port',
            '$boundPort',
            '--control-token',
            'wrong-token',
            'gui',
            'status',
          ],
          out,
        );
        expect(unauthCode, SuiteExitCode.controlUnreachable);

        // Valid token -> gui status & clear --connect succeed
        final (stCode, stEnv) = await _runJson(
          runner,
          [
            '--control-port',
            '$boundPort',
            '--control-token',
            'secret-token',
            'gui',
            'status',
          ],
          out,
        );
        expect(stCode, SuiteExitCode.ok, reason: 'stEnv=$stEnv');
        expect((stEnv['data'] as Map)['totalHostCount'], 2);

        final (clrCode, clrEnv) = await _runJson(
          runner,
          [
            '--connect',
            '--control-port',
            '$boundPort',
            '--control-token',
            'secret-token',
            'clear',
          ],
          out,
        );
        expect(clrCode, SuiteExitCode.ok, reason: 'clrEnv=$clrEnv');
        expect(cleared, isTrue);

        // Legacy raw newline-delimited TCP JSON handoff on the same port
        final socket = await Socket.connect(
          InternetAddress.loopbackIPv4,
          boundPort,
        );
        socket.writeln(
          jsonEncode({'subnet': '10.10.0.0/24', 'autoStart': true}),
        );
        await socket.flush();
        await socket.close();
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(legacyPayload, isNotNull);
        expect(legacyPayload!['subnet'], '10.10.0.0/24');
        expect(legacyPayload!['autoStart'], isTrue);
      },
    );

    test('AppLaunchArguments parses SuiteControlServer and data-dir flags', () {
      final parsed = AppLaunchArguments.parse([
        '--subnet',
        '10.20.0.0/24',
        '--control-port=44199',
        '--control-host',
        '127.0.0.1',
        '--control-token',
        'abc123',
        '--no-control-server',
        '--data-dir=/tmp/e2e_sandbox',
      ]);
      expect(parsed.subnet, '10.20.0.0/24');
      expect(parsed.controlPort, 44199);
      expect(parsed.controlHost, '127.0.0.1');
      expect(parsed.controlToken, 'abc123');
      expect(parsed.noControlServer, isTrue);
      expect(parsed.dataDir, '/tmp/e2e_sandbox');
    });

    test(
      'sweep --save-shared-db closes SharedDeviceDatabase.instance on exit',
      () async {
        final tempDir = Directory.systemTemp.createTempSync('arp_cli_shared_');
        addTearDown(() {
          if (SharedDeviceDatabase.instance.isInitialized) {
            SharedDeviceDatabase.instance.close();
          }
          SuitePaths.resetOverrides();
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        });
        SuitePaths.setDataDirOverride(tempDir.path);

        final out = StringBuffer();
        final err = StringBuffer();
        final runner = ArpScoutCliRunner(
          outSink: out,
          errSink: err,
          hasTerminal: false,
        );

        final (code, env) = await _runJson(
          runner,
          ['sweep', '--subnet', '127.0.0.1/32', '--save-shared-db'],
          out,
        );
        expect(code, SuiteExitCode.ok, reason: 'env=$env err=$err');
        expect(env['ok'], isTrue);
        expect(
          SharedDeviceDatabase.instance.isInitialized,
          isFalse,
          reason:
              'SharedDeviceDatabase.instance must be closed in finally so its '
              '1s periodic timer does not keep the CLI process alive.',
        );
      },
    );
  });
}
