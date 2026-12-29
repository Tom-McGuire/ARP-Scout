import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:network_suite_shared/network_suite_shared_core.dart';

import '../data/services/database/arp_database_service.dart';
import '../data/services/export/arp_export_formatter.dart';
import '../data/services/network/network_adapter_service.dart';
import '../data/services/oui/oui_lookup_service.dart';
import '../data/services/scanner/mdns_enrichment_service.dart';
import '../data/services/scanner/subnet_scanner_service.dart';
import '../data/services/scanner/web_port_probe_service.dart';
import '../domain/models/arp_filter.dart';
import '../domain/models/arp_host_record.dart';
import '../domain/models/host_status.dart';
import '../domain/models/open_web_port.dart';

/// Pure-Dart CLI runner for `arp_scout_cli` (zero Flutter imports).
class ArpScoutCliRunner extends SuiteCliRunner {
  static const String cliVersion = '0.9.2+1';

  ArpScoutCliRunner({
    SubnetScannerService? scannerService,
    WebPortProbeService? webPortProbeService,
    MdnsEnrichmentService? mdnsEnrichmentService,
    this.databaseFactory,
    this.runtimeRegistry,
    super.outSink,
    super.errSink,
    super.hasTerminal,
    super.environment,
    super.onShutdown,
  }) : _scannerService = scannerService ?? SubnetScannerService(),
       _webPortProbeService = webPortProbeService ?? WebPortProbeService(),
       _mdnsEnrichmentService =
           mdnsEnrichmentService ?? MdnsEnrichmentService(),
       super(
         appId: 'arp-scout',
         appName: 'ARP & Subnet Scout',
         version: cliVersion,
         executableName: 'arp_scout_cli',
         description:
             'Headless & GUI-connected ARP/Subnet discovery, conflict detection, and web port probe worker.',
         defaultControlPort: SuiteControlPorts.arpScout,
         supportedModes: const ['headless', 'connect'],
       ) {
    addCommand(_AdaptersCommand());
    addCommand(_SweepCommand());
    addCommand(_ArpCacheCommand());
    addCommand(_ConflictsCommand());
    addCommand(_ProbeWebCommand());
    addCommand(_ClearCommand());
    addCommand(_ExportCommand());
    addCommand(_GuiCommand());
  }

  final SubnetScannerService _scannerService;
  final WebPortProbeService _webPortProbeService;
  final MdnsEnrichmentService _mdnsEnrichmentService;
  final ArpDatabaseService Function()? databaseFactory;
  final SuiteRuntimeRegistry? runtimeRegistry;

  SubnetScannerService get scannerService => _scannerService;
  WebPortProbeService get webPortProbeService => _webPortProbeService;
  MdnsEnrichmentService get mdnsEnrichmentService => _mdnsEnrichmentService;

  ArpDatabaseService openDatabase() {
    if (databaseFactory != null) return databaseFactory!();
    return ArpDatabaseService.openPersistent();
  }

  SuiteControlClient resolveControlClient() {
    return SuiteControlClient.resolve(
      appIdOrAlias: appId,
      hostOverride: controlHost,
      portOverride: controlPortOption,
      tokenOverride: controlToken,
      runtimeRegistry: runtimeRegistry ?? SuiteRuntimeRegistry(),
      timeout: timeoutDuration ?? const Duration(seconds: 5),
    );
  }

  /// Sends `POST /action/<actionName>` with an explicit `Content-Length` header
  /// so dual-protocol `SuiteControlServer` (`onLegacyTcpJson != null`) parses
  /// the JSON body without `Transfer-Encoding: chunked`.
  Future<SuiteCliEnvelope> invokeControlAction(
    String actionName, [
    Map<String, dynamic> params = const {},
  ]) async {
    final resolved = resolveControlClient();
    final client = HttpClient()..connectionTimeout = resolved.timeout;
    try {
      final uri = Uri(
        scheme: 'http',
        host: resolved.host,
        port: resolved.port,
        path: '/action/${Uri.encodeComponent(actionName)}',
      );
      final encoded = utf8.encode(jsonEncode(params));
      final req = await client.postUrl(uri).timeout(resolved.timeout);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      req.headers.contentType = ContentType.json;
      req.contentLength = encoded.length;
      final token = resolved.authToken?.trim();
      if (token != null && token.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      req.add(encoded);

      final res = await req.close().timeout(resolved.timeout);
      final raw = await utf8.decoder.bind(res).join().timeout(resolved.timeout);
      if (res.statusCode == HttpStatus.unauthorized ||
          res.statusCode == HttpStatus.forbidden) {
        throw SuiteCliException(
          exitCode: SuiteExitCode.controlUnreachable,
          code: 'UNAUTHORIZED',
          message:
              'SuiteControlServer at ${resolved.host}:${resolved.port} rejected credentials (HTTP ${res.statusCode}).',
        );
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw SuiteCliException(
          exitCode: SuiteExitCode.runtimeError,
          code: 'INVALID_RESPONSE',
          message:
              'Unexpected non-object JSON response from ${resolved.host}:${resolved.port}.',
        );
      }
      return SuiteCliEnvelope.fromJson(decoded);
    } on SuiteCliException {
      rethrow;
    } on SocketException catch (e) {
      throw SuiteCliException(
        exitCode: SuiteExitCode.controlUnreachable,
        code: 'CONTROL_UNREACHABLE',
        message:
            'Could not connect to SuiteControlServer at ${resolved.host}:${resolved.port}: ${e.message}',
      );
    } on TimeoutException {
      throw SuiteCliException(
        exitCode: SuiteExitCode.controlUnreachable,
        code: 'CONTROL_TIMEOUT',
        message:
            'Timed out waiting for SuiteControlServer at ${resolved.host}:${resolved.port}.',
      );
    } finally {
      client.close(force: true);
    }
  }
}

class _AdaptersCommand extends SuiteCliCommand {
  @override
  String get name => 'adapters';

  @override
  String get description =>
      'List local IPv4 network adapters available for subnet scanning.';

  @override
  Future<int> run() async {
    final adapters = await NetworkAdapterService.getAvailableAdapters();
    final rows = adapters
        .where((a) => !a.isAllInterfaces)
        .map(
          (a) => {
            'name': a.name,
            'ipAddress': a.ipAddress,
            'subnetCidr': a.subnetCidr,
            'displayName': a.displayName,
          },
        )
        .toList();

    return emitSuccess(
      {'count': rows.length, 'adapters': rows},
      tableRenderer: (data) {
        if (rows.isEmpty) return 'No active IPv4 adapters found.';
        final buf = StringBuffer();
        buf.writeln('INTERFACE            IP ADDRESS       SUBNET CIDR');
        for (final r in rows) {
          buf.writeln(
            '${(r['name'] as String).padRight(20)} '
            '${(r['ipAddress'] as String).padRight(16)} '
            '${r['subnetCidr']}',
          );
        }
        return buf.toString().trimRight();
      },
    );
  }
}

class _SweepCommand extends SuiteCliCommand {
  _SweepCommand() {
    argParser
      ..addOption(
        'subnet',
        valueHelp: 'cidr|range',
        help:
            'Target IPv4 CIDR, hyphen range, single IP (e.g. 127.0.0.1/32), or multi-range expression.',
      )
      ..addFlag(
        'probe-web-ports',
        negatable: false,
        help: 'Probe common web UI ports (80, 443, 8080-8085) on online hosts.',
      )
      ..addFlag(
        'mdns',
        negatable: false,
        help: 'Run passive mDNS / Zeroconf enrichment during the sweep.',
      )
      ..addOption(
        'concurrency',
        defaultsTo: '32',
        valueHelp: 'n',
        help: 'Maximum concurrent ICMP probes (1..256).',
      )
      ..addFlag(
        'save-shared-db',
        negatable: false,
        help: 'Register newly discovered MACs into SharedDeviceDatabase.',
      );
  }

  @override
  String get name => 'sweep';

  @override
  String get description =>
      'Run an active L2/L3 subnet sweep (headless or connected to a running GUI).';

  @override
  Future<int> run() async {
    final cli = suiteRunner as ArpScoutCliRunner;
    final subnet = (argResults?['subnet'] as String?)?.trim() ?? '';
    final probeWebPorts = argResults?['probe-web-ports'] as bool? ?? false;
    final enableMdns = argResults?['mdns'] as bool? ?? false;
    final saveSharedDb = argResults?['save-shared-db'] as bool? ?? false;
    final concurrencyRaw = (argResults?['concurrency'] as String?)?.trim();
    final concurrency = int.tryParse(concurrencyRaw ?? '32');

    if (concurrency == null || concurrency < 1 || concurrency > 256) {
      return emitFailure(
        exitCode: SuiteExitCode.usageError,
        code: 'INVALID_ARGUMENT',
        message: 'Invalid --concurrency "$concurrencyRaw". Expected 1..256.',
      );
    }

    if (cli.forceConnect) {
      final response = await cli.invokeControlAction('sweep', {
        if (subnet.isNotEmpty) 'subnet': subnet,
        if (cli.adapterIp != null) 'adapterIp': cli.adapterIp,
        if (cli.adapterName != null) 'adapterName': cli.adapterName,
        'probeWebPorts': probeWebPorts,
        'mdns': enableMdns,
        'concurrency': concurrency,
      });
      if (!response.ok) {
        return emitFailure(
          exitCode: SuiteExitCode.runtimeError,
          code: response.error?.code ?? 'ACTION_FAILED',
          message: response.error?.message ?? 'GUI sweep action failed.',
          details: response.error?.details,
        );
      }
      return emitSuccess(response.data);
    }

    if (subnet.isEmpty) {
      return emitFailure(
        exitCode: SuiteExitCode.usageError,
        code: 'MISSING_ARGUMENT',
        message: 'Missing required --subnet <cidr|range> option.',
      );
    }

    final parsed = SubnetScannerService.parseTargetRanges(subnet);
    if (!parsed.isValid) {
      return emitFailure(
        exitCode: SuiteExitCode.usageError,
        code: 'INVALID_SUBNET',
        message: 'Invalid subnet or target range "$subnet".',
        details: {
          if (parsed.invalidTokens.isNotEmpty)
            'invalidTokens': parsed.invalidTokens,
        },
      );
    }

    final mdnsFuture = enableMdns
        ? cli.mdnsEnrichmentService.sniff()
        : Future.value(const <String, MdnsHostInfo>{});

    final sweepFuture = cli.scannerService.performSubnetSweep(
      targetSubnet: subnet,
      interfaceName: cli.adapterName ?? 'CLI',
      localInterfaceIp: cli.adapterIp,
      concurrency: concurrency,
    );

    List<ArpHostRecord> results;
    final timeout = cli.timeoutDuration;
    if (timeout != null) {
      try {
        results = await sweepFuture.timeout(timeout);
      } on TimeoutException {
        await cli.scannerService.cancelActiveScan();
        return emitFailure(
          exitCode: SuiteExitCode.timeout,
          code: 'TIMEOUT',
          message:
              'Subnet sweep timed out after ${timeout.inMilliseconds} ms.',
        );
      }
    } else {
      results = await sweepFuture;
    }

    final mdnsDiscoveries = await mdnsFuture;

    final openWebPortsByIp = probeWebPorts
        ? await cli.webPortProbeService.probeHosts(
            results
                .where(
                  (r) =>
                      r.status == HostStatus.online ||
                      r.status == HostStatus.icmpOnly,
                )
                .map((r) => r.ipAddress),
          )
        : const <String, List<OpenWebPort>>{};

    final db = cli.openDatabase();
    try {
      if (results.isNotEmpty) {
        db.upsertBatch(results);
      }
      if (mdnsDiscoveries.isNotEmpty) {
        db.applyMdnsEnrichment(mdnsDiscoveries);
      }
      db.reconcileSweepCompletion(
        subnet: subnet,
        activeIps: results.map((r) => r.ipAddress).toSet(),
        markMissingAsStale: parsed.hosts.length > 1,
      );

      final stored = db.queryHosts(
        offset: 0,
        limit: 5000,
        filter: const ArpFilterCriteria(),
      );

      if (saveSharedDb) {
        await SharedDeviceDatabase.instance.init();
        final now = DateTime.now().toUtc();
        for (final host in stored) {
          if (SharedDevice.isValidMac(host.macAddress) &&
              SharedDeviceDatabase.instance.getDeviceByMac(host.macAddress) ==
                  null) {
            final mac = SharedDevice.normalizeMac(host.macAddress);
            SharedDeviceDatabase.instance.upsertDevice(
              SharedDevice(
                macAddress: mac,
                name: host.hostname ?? 'Device (${mac.substring(9)})',
                vendor: host.vendor,
                deviceType: OuiLookup.inferCategory(
                  host.vendor,
                  host.hostname,
                ).key,
                sourceApp: 'arp-scout',
                createdAt: now,
                updatedAt: now,
              ),
            );
          }
        }
      }

      final hostPayload = stored.map((h) {
        final ports = openWebPortsByIp[h.ipAddress] ?? const <OpenWebPort>[];
        return {
          ...h.toJson(),
          if (ports.isNotEmpty)
            'openWebPorts': ports
                .map(
                  (p) => {
                    'port': p.port,
                    'scheme': p.scheme,
                    'isHttps': p.isHttps,
                    'url': p.buildUrl(h.ipAddress),
                  },
                )
                .toList(),
        };
      }).toList();

      return emitSuccess(
        {
          'subnet': subnet,
          'targetHostCount': parsed.hosts.length,
          'wasTruncated': parsed.wasTruncated,
          'discoveredCount': results.length,
          'conflictCount': stored.where((h) => h.hasConflict).length,
          'hosts': hostPayload,
        },
        tableRenderer: (_) {
          if (stored.isEmpty) return 'No active hosts discovered for $subnet.';
          final buf = StringBuffer();
          buf.writeln('IP ADDRESS       MAC ADDRESS        STATUS       VENDOR');
          for (final h in stored) {
            buf.writeln(
              '${h.ipAddress.padRight(16)} '
              '${h.macAddress.padRight(18)} '
              '${h.status.label.padRight(12)} '
              '${h.vendor}',
            );
          }
          return buf.toString().trimRight();
        },
      );
    } finally {
      db.close();
      if (saveSharedDb && SharedDeviceDatabase.instance.isInitialized) {
        SharedDeviceDatabase.instance.close();
      }
    }
  }
}

class _ArpCacheCommand extends SuiteCliCommand {
  _ArpCacheCommand() {
    argParser.addOption(
      'adapter-ip',
      valueHelp: 'ip',
      help: 'Filter ARP cache entries matching a specific interface IP/name.',
    );
  }

  @override
  String get name => 'arp-cache';

  @override
  String get description => 'Read and parse the local OS ARP / neighbor cache.';

  @override
  Future<int> run() async {
    final cli = suiteRunner as ArpScoutCliRunner;
    final filterAdapter =
        (argResults?['adapter-ip'] as String?)?.trim() ??
        cli.adapterIp ??
        cli.adapterName;

    final entries = await cli.scannerService.readSystemArpCache();
    final filtered = (filterAdapter != null && filterAdapter.isNotEmpty)
        ? entries
              .where(
                (e) => e.interfaceName.toLowerCase().contains(
                  filterAdapter.toLowerCase(),
                ),
              )
              .toList()
        : entries;

    final rows = filtered
        .map(
          (e) => {
            'ipAddress': e.ipAddress,
            'macAddress': e.macAddress,
            'vendor': OuiLookupService.lookupVendor(e.macAddress),
            'arpType': e.arpType,
            'interfaceName': e.interfaceName,
            'rawLine': e.rawLine,
          },
        )
        .toList();

    return emitSuccess(
      {'count': rows.length, 'entries': rows},
      tableRenderer: (_) {
        if (rows.isEmpty) return 'OS ARP cache is empty.';
        final buf = StringBuffer();
        buf.writeln('IP ADDRESS       MAC ADDRESS        TYPE       INTERFACE');
        for (final r in rows) {
          buf.writeln(
            '${(r['ipAddress'] as String).padRight(16)} '
            '${(r['macAddress'] as String).padRight(18)} '
            '${(r['arpType'] as String).padRight(10)} '
            '${r['interfaceName']}',
          );
        }
        return buf.toString().trimRight();
      },
    );
  }
}

class _ConflictsCommand extends SuiteCliCommand {
  _ConflictsCommand() {
    argParser.addOption(
      'subnet',
      valueHelp: 'cidr',
      help: 'Optional subnet filter to scope conflict inspection.',
    );
  }

  @override
  String get name => 'conflicts';

  @override
  String get description =>
      'List detected IP address / competing MAC conflicts.';

  @override
  Future<int> run() async {
    final cli = suiteRunner as ArpScoutCliRunner;
    final subnet = (argResults?['subnet'] as String?)?.trim();

    if (cli.forceConnect) {
      final client = cli.resolveControlClient();
      final response = await client.getResults();
      if (!response.ok) {
        return emitFailure(
          exitCode: SuiteExitCode.runtimeError,
          code: response.error?.code ?? 'RESULTS_FAILED',
          message: response.error?.message ?? 'Failed to fetch GUI results.',
        );
      }
      final rawHosts = (response.data is Map<String, dynamic>)
          ? ((response.data as Map<String, dynamic>)['hosts'] as List? ??
                const [])
          : const [];
      final conflicts = rawHosts.whereType<Map<String, dynamic>>().where((h) {
        final isConflict =
            h['status'] == HostStatus.conflict.label ||
            ((h['conflictingMacs'] as List?)?.length ?? 0) > 1;
        if (!isConflict) return false;
        if (subnet != null && subnet.isNotEmpty) {
          return h['subnet'] == subnet;
        }
        return true;
      }).toList();
      return emitSuccess({
        'count': conflicts.length,
        'conflicts': conflicts,
      });
    }

    final db = cli.openDatabase();
    try {
      final hosts = db.queryHosts(
        offset: 0,
        limit: 5000,
        filter: const ArpFilterCriteria(conflictsOnly: true),
      );
      final filtered = (subnet != null && subnet.isNotEmpty)
          ? hosts.where((h) => h.subnet == subnet).toList()
          : hosts;
      return emitSuccess({
        'count': filtered.length,
        'conflicts': filtered.map((h) => h.toJson()).toList(),
      });
    } finally {
      db.close();
    }
  }
}

class _ProbeWebCommand extends SuiteCliCommand {
  _ProbeWebCommand() {
    argParser
      ..addOption(
        'target',
        valueHelp: 'ip',
        help: 'Target IPv4 address to probe (e.g. 127.0.0.1).',
      )
      ..addOption(
        'ports',
        valueHelp: 'csv',
        help:
            'Optional comma-separated TCP ports (default: 80,443,8080,8081,8082,8083,8084,8085).',
      );
  }

  @override
  String get name => 'probe-web';

  @override
  String get description =>
      'Probe HTTP/HTTPS management web ports on a target IPv4 host.';

  @override
  Future<int> run() async {
    final cli = suiteRunner as ArpScoutCliRunner;
    final target = (argResults?['target'] as String?)?.trim() ?? '';
    if (target.isEmpty || !ArpHostRecord.isValidIpv4(target)) {
      return emitFailure(
        exitCode: SuiteExitCode.usageError,
        code: 'INVALID_TARGET',
        message: 'Valid IPv4 --target <ip> is required (got "$target").',
      );
    }

    List<OpenWebPort> portsToProbe = WebPortProbeService.targetPorts;
    final rawPorts = (argResults?['ports'] as String?)?.trim();
    if (rawPorts != null && rawPorts.isNotEmpty) {
      final parsed = <OpenWebPort>[];
      for (final token in rawPorts.split(',')) {
        final t = token.trim();
        if (t.isEmpty) continue;
        final p = int.tryParse(t);
        if (p == null || p < 1 || p > 65535) {
          return emitFailure(
            exitCode: SuiteExitCode.usageError,
            code: 'INVALID_PORT',
            message: 'Invalid port "$t" in --ports.',
          );
        }
        parsed.add(OpenWebPort(port: p, isHttps: p == 443 || p == 8443));
      }
      if (parsed.isEmpty) {
        return emitFailure(
          exitCode: SuiteExitCode.usageError,
          code: 'INVALID_PORT',
          message: 'No valid ports specified in --ports.',
        );
      }
      portsToProbe = parsed;
    }

    final open = await cli.webPortProbeService.probeHost(
      target,
      ports: portsToProbe,
    );

    final openJson = open
        .map(
          (p) => {
            'port': p.port,
            'scheme': p.scheme,
            'isHttps': p.isHttps,
            'url': p.buildUrl(target),
            'displayLabel': p.displayLabel,
          },
        )
        .toList();

    return emitSuccess(
      {
        'target': target,
        'probedPorts': portsToProbe.map((p) => p.port).toList(),
        'openCount': openJson.length,
        'openPorts': openJson,
      },
      tableRenderer: (_) {
        if (openJson.isEmpty) {
          return 'No open web ports detected on $target.';
        }
        final buf = StringBuffer();
        buf.writeln('PORT   SCHEME  URL');
        for (final p in openJson) {
          buf.writeln(
            '${p['port'].toString().padRight(6)} '
            '${(p['scheme'] as String).padRight(7)} '
            '${p['url']}',
          );
        }
        return buf.toString().trimRight();
      },
    );
  }
}

class _ClearCommand extends SuiteCliCommand {
  @override
  String get name => 'clear';

  @override
  String get description =>
      'Clear discovered ARP hosts (in persistent DB or running GUI via --connect).';

  @override
  Future<int> run() async {
    final cli = suiteRunner as ArpScoutCliRunner;
    if (cli.forceConnect) {
      final response = await cli.invokeControlAction('clear');
      if (!response.ok) {
        return emitFailure(
          exitCode: SuiteExitCode.runtimeError,
          code: response.error?.code ?? 'CLEAR_FAILED',
          message: response.error?.message ?? 'Failed to clear GUI hosts.',
        );
      }
      return emitSuccess(response.data);
    }

    final db = cli.openDatabase();
    try {
      db.clearAll();
      return emitSuccess({'cleared': true});
    } finally {
      db.close();
    }
  }
}

class _ExportCommand extends SuiteCliCommand {
  _ExportCommand() {
    argParser
      ..addOption(
        'format',
        allowed: const ['csv', 'json'],
        defaultsTo: 'json',
        help: 'Export file format (csv or json).',
      )
      ..addOption(
        'out',
        valueHelp: 'file',
        help: 'Output file path to write exported records.',
      );
  }

  @override
  String get name => 'export';

  @override
  String get description =>
      'Export discovered ARP host records as CSV or JSON to a file.';

  @override
  Future<int> run() async {
    final cli = suiteRunner as ArpScoutCliRunner;
    final fmt = (argResults?['format'] as String?) ?? 'json';
    final outPath =
        (argResults?['out'] as String?)?.trim() ??
        (cli.globalResults?.option('out')?.trim());

    if (outPath == null || outPath.isEmpty) {
      return emitFailure(
        exitCode: SuiteExitCode.usageError,
        code: 'MISSING_ARGUMENT',
        message: 'Missing required --out <file> path for export.',
      );
    }

    final db = cli.openDatabase();
    try {
      final records = db.queryHosts(
        offset: 0,
        limit: 100000,
        filter: const ArpFilterCriteria(),
      );
      final content = fmt == 'csv'
          ? ArpExportFormatter.buildCsv(records)
          : ArpExportFormatter.buildJson(records);

      final file = File(outPath);
      if (!file.parent.existsSync()) {
        file.parent.createSync(recursive: true);
      }
      await file.writeAsString(content);

      return emitSuccess({
        'format': fmt,
        'recordCount': records.length,
        'outputPath': file.path,
      });
    } finally {
      db.close();
    }
  }
}

class _GuiCommand extends SuiteCliCommand {
  _GuiCommand() {
    addSubcommand(_GuiStatusCommand());
    addSubcommand(_GuiResultsCommand());
    addSubcommand(_GuiShutdownCommand());
  }

  @override
  String get name => 'gui';

  @override
  String get description =>
      'Inspect or control a running ARP & Subnet Scout GUI via SuiteControlServer.';
}

class _GuiStatusCommand extends SuiteCliCommand {
  @override
  String get name => 'status';

  @override
  String get description => 'Query GET /status on the running GUI.';

  @override
  Future<int> run() async {
    final cli = suiteRunner as ArpScoutCliRunner;
    final res = await cli.resolveControlClient().getStatus();
    if (!res.ok) {
      return emitFailure(
        exitCode: SuiteExitCode.runtimeError,
        code: res.error?.code ?? 'STATUS_FAILED',
        message: res.error?.message ?? 'GUI status request failed.',
      );
    }
    return emitSuccess(res.data);
  }
}

class _GuiResultsCommand extends SuiteCliCommand {
  @override
  String get name => 'results';

  @override
  String get description => 'Query GET /results on the running GUI.';

  @override
  Future<int> run() async {
    final cli = suiteRunner as ArpScoutCliRunner;
    final res = await cli.resolveControlClient().getResults();
    if (!res.ok) {
      return emitFailure(
        exitCode: SuiteExitCode.runtimeError,
        code: res.error?.code ?? 'RESULTS_FAILED',
        message: res.error?.message ?? 'GUI results request failed.',
      );
    }
    return emitSuccess(res.data);
  }
}

class _GuiShutdownCommand extends SuiteCliCommand {
  @override
  String get name => 'shutdown';

  @override
  String get description => 'Request graceful shutdown via POST /shutdown.';

  @override
  Future<int> run() async {
    final cli = suiteRunner as ArpScoutCliRunner;
    final res = await cli.resolveControlClient().shutdown();
    if (!res.ok) {
      return emitFailure(
        exitCode: SuiteExitCode.runtimeError,
        code: res.error?.code ?? 'SHUTDOWN_FAILED',
        message: res.error?.message ?? 'GUI shutdown request failed.',
      );
    }
    return emitSuccess(res.data);
  }
}
