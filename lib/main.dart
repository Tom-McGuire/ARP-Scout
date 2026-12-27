import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:network_suite_shared/network_suite_shared.dart';
import 'package:provider/provider.dart';

import 'cli/arp_scout_cli_runner.dart';
import 'data/services/ipc/app_launch_arguments.dart';
import 'data/services/storage/suite_theme_sync_service.dart';
import 'ui/features/scout/view_models/arp_scout_view_model.dart';
import 'ui/features/scout/views/arp_scout_screen.dart';
import 'ui/theme/app_theme.dart';

void main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  // Parse cold-start CLI args first so --data-dir sandboxing applies before DB init.
  final cliArgs = AppLaunchArguments.parse(args);
  if (cliArgs.dataDir != null) {
    SuitePaths.setDataDirOverride(cliArgs.dataDir);
  }

  try {
    await SharedDeviceDatabase.instance.init();
  } catch (e) {
    debugPrint('Shared database offline: $e');
  }
  try {
    await SharedLogDatabase.instance.init();
  } catch (e) {
    debugPrint('Shared log database offline: $e');
  }

  final initialMode = await SuiteThemeSyncService.getThemeMode();
  AppTheme.isDark = (initialMode == 'dark');

  final viewModel = ArpScoutViewModel(
    initialSubnet: cliArgs.subnet,
    initialAdapterIp: cliArgs.adapterIp,
    initialAdapterName: cliArgs.adapterName,
    autoStart: cliArgs.autoStart,
  );

  SuiteControlServer? controlServer;
  if (!cliArgs.noControlServer) {
    final token =
        cliArgs.controlToken ?? Platform.environment['SCOUT_CONTROL_TOKEN'];
    controlServer = SuiteControlServer(
      appId: 'arp-scout',
      version: ArpScoutCliRunner.cliVersion,
      port: cliArgs.controlPort ?? SuiteControlPorts.arpScout,
      host: cliArgs.controlHost ?? '127.0.0.1',
      mode: 'gui',
      authToken: token,
      runtimeRegistry: SuiteRuntimeRegistry(dataDirOverride: cliArgs.dataDir),
      onLegacyTcpJson: (payload) async {
        await viewModel.handleIncomingCommand(
          subnet: payload['subnet'] as String?,
          adapterIp: payload['adapterIp'] as String?,
          adapterName: payload['adapterName'] as String?,
          autoStart: payload['autoStart'] == true,
        );
      },
      onStatus: () => {
        'running': true,
        'isScanning': viewModel.scanProgress.isScanning,
        'isWatching': viewModel.scanProgress.isContinuousWatch,
        'isDemoMode': viewModel.isDemoMode,
        'targetSubnet': viewModel.scanProgress.targetSubnet,
        'selectedAdapter': viewModel.selectedAdapter.name,
        'selectedAdapterIp': viewModel.selectedAdapter.ipAddress,
        'totalHostCount': viewModel.totalHostCount,
        'conflictCount': viewModel.conflictCount,
        'currentPhase': viewModel.scanProgress.currentPhase,
      },
      onCapabilities: () => {
        'appId': 'arp-scout',
        'version': ArpScoutCliRunner.cliVersion,
        'modes': const ['gui', 'headless', 'connect'],
        'actions': const [
          'sweep',
          'arp-cache',
          'probe-web',
          'clear',
          'stop',
          'demo-start',
          'demo-end',
        ],
      },
      onAction: (actionName, params) async {
        switch (actionName) {
          case 'sweep':
            await viewModel.handleIncomingCommand(
              subnet: params['subnet'] as String?,
              adapterIp: params['adapterIp'] as String?,
              adapterName: params['adapterName'] as String?,
              autoStart: true,
            );
            return {
              'started': true,
              'targetSubnet': viewModel.scanProgress.targetSubnet,
              'totalHostCount': viewModel.totalHostCount,
            };
          case 'arp-cache':
            await viewModel.startSubnetScan(arpCacheOnly: true);
            return {'totalHostCount': viewModel.totalHostCount};
          case 'probe-web':
            final target = (params['target'] as String?)?.trim();
            if (target == null || target.isEmpty) {
              throw ArgumentError('Missing required "target" parameter.');
            }
            await viewModel.probeHostWebPorts(target);
            return {'probed': target};
          case 'clear':
            viewModel.clearHosts();
            return {'cleared': true};
          case 'stop':
            await viewModel.stopAllServices();
            return {'stopped': true};
          case 'demo-start':
            viewModel.startDemoWalkthrough();
            return {'isDemoMode': viewModel.isDemoMode};
          case 'demo-end':
            viewModel.endDemoWalkthrough();
            return {'isDemoMode': viewModel.isDemoMode};
          default:
            throw UnsupportedError('Unknown action "$actionName".');
        }
      },
      onResults: () => {
        'targetSubnet': viewModel.scanProgress.targetSubnet,
        'totalHostCount': viewModel.totalHostCount,
        'conflictCount': viewModel.conflictCount,
        'hosts': viewModel.hosts.map((h) => h.toJson()).toList(),
      },
      onShutdown: () async {
        await viewModel.stopAllServices();
        await controlServer?.stop();
        unawaited(
          Future<void>.delayed(const Duration(milliseconds: 100), () {
            exit(0);
          }),
        );
      },
    );

    try {
      await controlServer.start();
    } catch (e) {
      debugPrint('SuiteControlServer could not bind: $e');
      controlServer = null;
    }
  }

  runApp(
    ArpScoutApp(
      viewModel: viewModel,
      onBeforeAppExit: () async {
        await controlServer?.stop();
      },
    ),
  );
}

class ArpScoutApp extends StatefulWidget {
  const ArpScoutApp({
    super.key,
    this.viewModel,
    this.initialSubnet,
    this.initialAdapterIp,
    this.initialAdapterName,
    this.autoStart = false,
    this.onBeforeAppExit,
  });

  final ArpScoutViewModel? viewModel;
  final String? initialSubnet;
  final String? initialAdapterIp;
  final String? initialAdapterName;
  final bool autoStart;
  final Future<void> Function()? onBeforeAppExit;

  @override
  State<ArpScoutApp> createState() => _ArpScoutAppState();
}

class _ArpScoutAppState extends State<ArpScoutApp> {
  StreamSubscription<void>? _dbSub;
  String _themeMode = AppTheme.isDark ? 'dark' : 'light';

  @override
  void initState() {
    super.initState();
    _syncTheme();
    _dbSub = SharedDeviceDatabase.instance.onDatabaseChanged.listen((_) {
      _syncTheme();
    });
  }

  Future<void> _syncTheme() async {
    final mode = await SuiteThemeSyncService.getThemeMode();
    if (mounted && mode != _themeMode) {
      setState(() {
        _themeMode = mode;
        AppTheme.isDark = (mode == 'dark');
      });
    }
  }

  @override
  void dispose() {
    _dbSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveVm = widget.viewModel;
    final app = MaterialApp(
      title: 'ARP & Subnet Scout',
      debugShowCheckedModeBanner: false,
      themeMode: AppTheme.isDark ? ThemeMode.dark : ThemeMode.light,
      theme: AppTheme.lightTheme(),
      darkTheme: AppTheme.darkTheme(),
      home: KeyedSubtree(
        key: ValueKey(_themeMode),
        child: ArpScoutScreen(onBeforeAppExit: widget.onBeforeAppExit),
      ),
    );

    if (effectiveVm != null) {
      return ChangeNotifierProvider<ArpScoutViewModel>.value(
        value: effectiveVm,
        child: app,
      );
    }

    return ChangeNotifierProvider<ArpScoutViewModel>(
      create: (_) => ArpScoutViewModel(
        initialSubnet: widget.initialSubnet,
        initialAdapterIp: widget.initialAdapterIp,
        initialAdapterName: widget.initialAdapterName,
        autoStart: widget.autoStart,
      ),
      child: app,
    );
  }
}
