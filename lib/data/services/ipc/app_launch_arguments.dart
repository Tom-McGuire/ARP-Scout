/// Model and parser for command line arguments passed to ARP Scout.
///
/// Supported flags:
/// - `--subnet <cidr>` or `--subnet=<cidr>`: Target subnet CIDR (e.g. 192.168.1.0/24).
/// - `--adapter-ip <ip>` or `--adapter-ip=<ip>`: Local network adapter IPv4 address.
/// - `--adapter-name <name>` or `--adapter-name=<name>`: Local network adapter interface name.
/// - `--target <ip>` or `--target=<ip>`: Specific destination IP.
/// - `--auto-start`: Automatically initiate subnet sweep immediately after launch.
/// - `--control-port <port>`: Override loopback `SuiteControlServer` port (default `44102`).
/// - `--control-host <host>`: Override `SuiteControlServer` bind host (default `127.0.0.1`).
/// - `--control-token <token>`: Bearer auth token for `SuiteControlServer`.
/// - `--no-control-server`: Disable the embedded `SuiteControlServer`.
/// - `--data-dir <path>`: Override suite data & runtime directory (`SuitePaths`).
class AppLaunchArguments {
  const AppLaunchArguments({
    this.subnet,
    this.adapterIp,
    this.adapterName,
    this.target,
    this.autoStart = false,
    this.controlPort,
    this.controlHost,
    this.controlToken,
    this.noControlServer = false,
    this.dataDir,
  });

  final String? subnet;
  final String? adapterIp;
  final String? adapterName;
  final String? target;
  final bool autoStart;
  final int? controlPort;
  final String? controlHost;
  final String? controlToken;
  final bool noControlServer;
  final String? dataDir;

  static String? _clean(String? value) {
    final trimmed = value?.trim();
    return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
  }

  /// Parses raw command line arguments.
  static AppLaunchArguments parse(List<String> args) {
    String? subnet;
    String? adapterIp;
    String? adapterName;
    String? target;
    bool autoStart = false;
    int? controlPort;
    String? controlHost;
    String? controlToken;
    bool noControlServer = false;
    String? dataDir;

    for (var i = 0; i < args.length; i++) {
      final arg = args[i];

      if (arg == '--subnet' && i + 1 < args.length) {
        subnet = args[++i].trim();
      } else if (arg.startsWith('--subnet=')) {
        subnet = arg.substring('--subnet='.length).trim();
      } else if (arg == '--adapter-ip' && i + 1 < args.length) {
        adapterIp = args[++i].trim();
      } else if (arg.startsWith('--adapter-ip=')) {
        adapterIp = arg.substring('--adapter-ip='.length).trim();
      } else if (arg == '--adapter-name' && i + 1 < args.length) {
        adapterName = args[++i].trim();
      } else if (arg.startsWith('--adapter-name=')) {
        adapterName = arg.substring('--adapter-name='.length).trim();
      } else if (arg == '--target' && i + 1 < args.length) {
        target = args[++i].trim();
      } else if (arg.startsWith('--target=')) {
        target = arg.substring('--target='.length).trim();
      } else if (arg == '--auto-start') {
        autoStart = true;
      } else if (arg == '--control-port' && i + 1 < args.length) {
        controlPort = int.tryParse(args[++i].trim());
      } else if (arg.startsWith('--control-port=')) {
        controlPort = int.tryParse(
          arg.substring('--control-port='.length).trim(),
        );
      } else if (arg == '--control-host' && i + 1 < args.length) {
        controlHost = args[++i].trim();
      } else if (arg.startsWith('--control-host=')) {
        controlHost = arg.substring('--control-host='.length).trim();
      } else if (arg == '--control-token' && i + 1 < args.length) {
        controlToken = args[++i].trim();
      } else if (arg.startsWith('--control-token=')) {
        controlToken = arg.substring('--control-token='.length).trim();
      } else if (arg == '--no-control-server') {
        noControlServer = true;
      } else if (arg == '--data-dir' && i + 1 < args.length) {
        dataDir = args[++i].trim();
      } else if (arg.startsWith('--data-dir=')) {
        dataDir = arg.substring('--data-dir='.length).trim();
      }
    }

    return AppLaunchArguments(
      subnet: _clean(subnet),
      adapterIp: _clean(adapterIp),
      adapterName: _clean(adapterName),
      target: _clean(target),
      autoStart: autoStart,
      controlPort:
          (controlPort != null && controlPort >= 0 && controlPort <= 65535)
          ? controlPort
          : null,
      controlHost: _clean(controlHost),
      controlToken: _clean(controlToken),
      noControlServer: noControlServer,
      dataDir: _clean(dataDir),
    );
  }

  @override
  String toString() {
    return 'AppLaunchArguments(subnet: $subnet, adapterIp: $adapterIp, '
        'adapterName: $adapterName, target: $target, autoStart: $autoStart, '
        'controlPort: $controlPort, controlHost: $controlHost, '
        'noControlServer: $noControlServer, dataDir: $dataDir)';
  }
}
