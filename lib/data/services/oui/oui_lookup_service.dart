import 'package:network_suite_shared/network_suite_shared_core.dart';

class OuiLookupService {
  /// Looks up the hardware vendor for a given MAC address string
  /// using the consolidated [OuiLookup] utility in `network_suite_shared`.
  static String lookupVendor(String rawMac) {
    final prefix = OuiLookup.formatOuiPrefix(rawMac);
    if (prefix == null) {
      return 'Unresolved L2 MAC';
    }

    final resolved = OuiLookup.lookupVendorOrNull(rawMac);
    if (resolved != null) {
      if (resolved == 'Randomized / Private MAC') {
        return 'Locally Administered / Randomized MAC';
      }
      return resolved;
    }

    return 'Unknown OUI ($prefix)';
  }
}
