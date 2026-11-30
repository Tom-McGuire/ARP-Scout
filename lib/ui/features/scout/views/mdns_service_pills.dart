import 'package:material_ui/material_ui.dart';

import '../../../../data/services/scanner/mdns_enrichment_service.dart';
import '../../../../domain/models/arp_host_record.dart';

const Color mdnsServiceColor = Color(0xFF8B5CF6);

/// Inline compact pills for advertised mDNS / Zeroconf service types.
class MdnsServicePills extends StatelessWidget {
  const MdnsServicePills({
    super.key,
    required this.record,
    this.maxVisible = 2,
  });

  final ArpHostRecord record;
  final int maxVisible;

  @override
  Widget build(BuildContext context) {
    if (record.mdnsServices.isEmpty) {
      return const SizedBox.shrink();
    }

    final visible = record.mdnsServices.take(maxVisible).toList();
    final remaining = record.mdnsServices.length - visible.length;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final service in visible) _pill(service),
        if (remaining > 0)
          Tooltip(
            message: record.mdnsServices.join(', '),
            child: Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: mdnsServiceColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: mdnsServiceColor.withValues(alpha: 0.5),
                  ),
                ),
                child: Text(
                  '+$remaining',
                  style: const TextStyle(
                    fontSize: 9,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                    color: mdnsServiceColor,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _pill(String service) {
    final label = MdnsEnrichmentService.friendlyServiceLabel(service);
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Tooltip(
        message: 'mDNS service: $service',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(
            color: mdnsServiceColor.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: mdnsServiceColor.withValues(alpha: 0.65)),
          ),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 9,
              fontFamily: 'monospace',
              fontWeight: FontWeight.bold,
              color: mdnsServiceColor,
            ),
          ),
        ),
      ),
    );
  }
}
