import 'package:material_ui/material_ui.dart';

import '../../domain/models/host_status.dart';

extension HostStatusUi on HostStatus {
  Color get color {
    switch (this) {
      case HostStatus.conflict:
        return const Color(0xFFEF4444);
      case HostStatus.online:
        return const Color(0xFF10B981);
      case HostStatus.arpOnly:
        return const Color(0xFF38BDF8);
      case HostStatus.icmpOnly:
        return const Color(0xFFF59E0B);
      case HostStatus.stale:
        return const Color(0xFF9CA3AF);
    }
  }

  IconData get icon {
    switch (this) {
      case HostStatus.conflict:
        return Icons.warning_amber_rounded;
      case HostStatus.online:
        return Icons.check_circle_outline;
      case HostStatus.arpOnly:
        return Icons.lan_outlined;
      case HostStatus.icmpOnly:
        return Icons.router_outlined;
      case HostStatus.stale:
        return Icons.history;
    }
  }
}
