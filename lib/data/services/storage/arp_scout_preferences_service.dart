import 'dart:convert';
import 'dart:io';
import 'package:network_suite_shared/network_suite_shared_core.dart';
import 'package:path/path.dart' as p;

class ArpScoutPreferences {
  const ArpScoutPreferences({
    this.showAutoDetected = false,
    this.hiddenDeviceMacs = const {},
    this.explicitlyShownMacs = const {},
    this.selectedDeviceMacs = const {},
    this.savedTargetProfiles = const {},
  });

  final bool showAutoDetected;
  final Set<String> hiddenDeviceMacs;
  final Set<String> explicitlyShownMacs;
  final Set<String> selectedDeviceMacs;
  final Map<String, String> savedTargetProfiles;

  ArpScoutPreferences copyWith({
    bool? showAutoDetected,
    Set<String>? hiddenDeviceMacs,
    Set<String>? explicitlyShownMacs,
    Set<String>? selectedDeviceMacs,
    Map<String, String>? savedTargetProfiles,
  }) {
    return ArpScoutPreferences(
      showAutoDetected: showAutoDetected ?? this.showAutoDetected,
      hiddenDeviceMacs: hiddenDeviceMacs ?? this.hiddenDeviceMacs,
      explicitlyShownMacs: explicitlyShownMacs ?? this.explicitlyShownMacs,
      selectedDeviceMacs: selectedDeviceMacs ?? this.selectedDeviceMacs,
      savedTargetProfiles: savedTargetProfiles ?? this.savedTargetProfiles,
    );
  }

  Map<String, dynamic> toJson() => {
        'showAutoDetected': showAutoDetected,
        'hiddenDeviceMacs': hiddenDeviceMacs.toList(),
        'explicitlyShownMacs': explicitlyShownMacs.toList(),
        'selectedDeviceMacs': selectedDeviceMacs.toList(),
        'savedTargetProfiles': savedTargetProfiles,
      };

  factory ArpScoutPreferences.fromJson(Map<String, dynamic> json) {
    final showAuto = json['showAutoDetected'] is bool
        ? json['showAutoDetected'] as bool
        : false;

    final hiddenList = json['hiddenDeviceMacs'] as List<dynamic>?;
    final hiddenSet = hiddenList != null
        ? hiddenList
            .whereType<String>()
            .map((m) => SharedDevice.isValidMac(m) ? SharedDevice.normalizeMac(m) : m)
            .toSet()
        : <String>{};

    final shownList = json['explicitlyShownMacs'] as List<dynamic>?;
    final shownSet = shownList != null
        ? shownList
            .whereType<String>()
            .map((m) => SharedDevice.isValidMac(m) ? SharedDevice.normalizeMac(m) : m)
            .toSet()
        : <String>{};

    final selectedList = json['selectedDeviceMacs'] as List<dynamic>?;
    final selectedSet = selectedList != null
        ? selectedList
            .whereType<String>()
            .map((m) => SharedDevice.isValidMac(m) ? SharedDevice.normalizeMac(m) : m)
            .toSet()
        : <String>{};

    final profilesRaw = json['savedTargetProfiles'];
    final savedProfiles = <String, String>{};
    if (profilesRaw is Map) {
      for (final entry in profilesRaw.entries) {
        if (entry.key is String && entry.value is String) {
          final k = (entry.key as String).trim();
          final v = (entry.value as String).trim();
          if (k.isNotEmpty && v.isNotEmpty) {
            savedProfiles[k] = v;
          }
        }
      }
    }

    return ArpScoutPreferences(
      showAutoDetected: showAuto,
      hiddenDeviceMacs: hiddenSet,
      explicitlyShownMacs: shownSet,
      selectedDeviceMacs: selectedSet,
      savedTargetProfiles: savedProfiles,
    );
  }
}

class ArpScoutPreferencesService {
  static const String preferencesFileName = 'arp_scout_prefs.json';

  static File getPreferencesFile({String? dataDirOverride}) {
    final dir = SuitePaths.rootDataDir(dataDirOverride: dataDirOverride);
    return File(p.join(dir, preferencesFileName));
  }

  static Future<ArpScoutPreferences> loadPreferences() async {
    try {
      final file = getPreferencesFile();
      if (!await file.exists()) {
        return const ArpScoutPreferences();
      }
      final raw = await file.readAsString();
      final json = jsonDecode(raw);
      if (json is Map<String, dynamic>) {
        return ArpScoutPreferences.fromJson(json);
      }
    } catch (_) {}
    return const ArpScoutPreferences();
  }

  static Future<void> savePreferences(ArpScoutPreferences prefs) async {
    try {
      final file = getPreferencesFile();
      if (!file.parent.existsSync()) {
        file.parent.createSync(recursive: true);
      }
      await file.writeAsString(jsonEncode(prefs.toJson()));
    } catch (_) {}
  }
}
