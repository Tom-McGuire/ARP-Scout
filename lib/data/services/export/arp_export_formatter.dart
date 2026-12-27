import 'dart:convert';
import 'package:csv/csv.dart';
import '../../../domain/models/arp_host_record.dart';

/// Pure-Dart CSV and JSON formatter for [ArpHostRecord] tables (usable by both
/// the GUI [ExportService] and headless `arp_scout_cli`).
class ArpExportFormatter {
  static bool _isFormulaTrigger(String ch) {
    return ch == '=' ||
        ch == '+' ||
        ch == '-' ||
        ch == '@' ||
        ch == '\t' ||
        ch == '\r' ||
        ch == '\n' ||
        ch == '|';
  }

  static String sanitizeForCsv(String? value) {
    if (value == null || value.isEmpty) return '';
    final firstChar = value[0];
    final trimmed = value.trimLeft();
    final firstNonSpace = trimmed.isNotEmpty ? trimmed[0] : '';
    if (_isFormulaTrigger(firstChar) ||
        (firstNonSpace.isNotEmpty && _isFormulaTrigger(firstNonSpace))) {
      return "'$value";
    }
    return value;
  }

  static String buildCsv(List<ArpHostRecord> records) {
    final rows = <List<dynamic>>[
      [
        'IP Address',
        'MAC Address',
        'Vendor (OUI)',
        'Hostname',
        'Custom Name',
        'Status',
        'Discovery Method',
        'ARP Type',
        'RTT (ms)',
        'TTL',
        'Subnet',
        'Interface',
        'Conflicting MACs',
        'Associated IPs',
        'First Seen',
        'Last Seen',
        'Notes',
      ],
      ...records.map(
        (r) => [
          sanitizeForCsv(r.ipAddress),
          sanitizeForCsv(r.macAddress),
          sanitizeForCsv(r.vendor),
          sanitizeForCsv(r.hostname),
          sanitizeForCsv(r.customName),
          sanitizeForCsv(r.status.label),
          sanitizeForCsv(r.discoveryMethod),
          sanitizeForCsv(r.arpType),
          r.rttMs?.toStringAsFixed(2) ?? '',
          r.ttl?.toString() ?? '',
          sanitizeForCsv(r.subnet),
          sanitizeForCsv(r.interfaceName),
          sanitizeForCsv(r.conflictingMacs.join(' | ')),
          sanitizeForCsv(r.associatedIps.join(' | ')),
          r.firstSeen.toIso8601String(),
          r.lastSeen.toIso8601String(),
          sanitizeForCsv(r.notes),
        ],
      ),
    ];

    return Csv().encode(rows);
  }

  static String buildJson(List<ArpHostRecord> records) {
    return const JsonEncoder.withIndent(
      '  ',
    ).convert(records.map((r) => r.toJson()).toList());
  }
}
