import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import '../../../domain/models/arp_host_record.dart';
import 'arp_export_formatter.dart';

class ExportService {
  static String sanitizeForCsv(String? value) =>
      ArpExportFormatter.sanitizeForCsv(value);

  static String buildCsv(List<ArpHostRecord> records) =>
      ArpExportFormatter.buildCsv(records);

  static Future<String?> exportToCsv(List<ArpHostRecord> records) async {
    final csvContent = buildCsv(records);
    final bytes = Uint8List.fromList(utf8.encode(csvContent));
    final uri = await FilePicker.saveFile(
      dialogTitle: 'Export ARP & Subnet Table as CSV',
      fileName:
          'arp_scout_${DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first}.csv',
      bytes: bytes,
    );

    if (uri == null) return null;
    try {
      return uri.toFilePath();
    } catch (_) {
      return uri.path;
    }
  }

  static Future<String?> exportToJson(List<ArpHostRecord> records) async {
    final jsonString = const JsonEncoder.withIndent('  ').convert(
      records.map((r) => r.toJson()).toList(),
    );
    final bytes = Uint8List.fromList(utf8.encode(jsonString));
    final uri = await FilePicker.saveFile(
      dialogTitle: 'Export ARP & Subnet Table as JSON',
      fileName:
          'arp_scout_${DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first}.json',
      bytes: bytes,
    );

    if (uri == null) return null;
    try {
      return uri.toFilePath();
    } catch (_) {
      return uri.path;
    }
  }
}
