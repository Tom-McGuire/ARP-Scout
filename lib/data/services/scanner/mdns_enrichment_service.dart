import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// Aggregated passive mDNS / Zeroconf discovery data for a single IPv4 host.
class MdnsHostInfo {
  const MdnsHostInfo({
    this.hostname,
    this.services = const [],
  });

  final String? hostname;
  final List<String> services;

  bool get isEmpty =>
      (hostname == null || hostname!.trim().isEmpty) && services.isEmpty;
}

/// Passive multicast DNS (`224.0.0.251:5353`) listener and RFC 1035/6762 parser
/// that enriches discovered IP hosts with `.local` hostnames and advertised
/// service types (`_sacn._udp`, `_artnet._udp`, `_netaudio-arc._udp`, `_ssh._tcp`, etc.).
class MdnsEnrichmentService {
  MdnsEnrichmentService({
    this.listenWindow = const Duration(seconds: 3),
  });

  static const String mdnsMulticastAddress = '224.0.0.251';
  static const int mdnsPort = 5353;

  final Duration listenWindow;

  /// Listens passively on `224.0.0.251:5353` for [listenWindow] and returns
  /// discovered hostnames and advertised service types keyed by IPv4 address.
  ///
  /// Gracefully returns an empty map if the UDP socket cannot be bound or
  /// multicast join is unsupported on the current OS/interface.
  Future<Map<String, MdnsHostInfo>> sniff() async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        mdnsPort,
        reuseAddress: true,
        reusePort: !Platform.isWindows,
      );
      socket.joinMulticast(InternetAddress(mdnsMulticastAddress));

      final packets = <Uint8List>[];
      final sub = socket.listen((event) {
        if (event == RawSocketEvent.read) {
          final dg = socket?.receive();
          if (dg != null && dg.data.length >= 12) {
            packets.add(Uint8List.fromList(dg.data));
          }
        }
      });

      await Future<void>.delayed(listenWindow);
      await sub.cancel();
      return parsePackets(packets);
    } catch (_) {
      return const {};
    } finally {
      socket?.close();
    }
  }

  /// Parses a batch of raw mDNS UDP payloads and correlates A, PTR, and SRV
  /// records into per-IPv4 [MdnsHostInfo] records.
  static Map<String, MdnsHostInfo> parsePackets(Iterable<Uint8List> packets) {
    final hostnameToIps = <String, Set<String>>{};
    final ipToHostname = <String, String>{};
    // Maps target hostname (lowercase, no trailing dot) -> set of service types (e.g. `_sacn._udp`)
    final hostnameToServices = <String, Set<String>>{};
    // Maps instance full name (lowercase) -> service type (e.g. `_sacn._udp`)
    final instanceToService = <String, String>{};
    // Maps instance full name (lowercase) -> target hostname (lowercase)
    final instanceToTarget = <String, String>{};

    for (final packet in packets) {
      _parseSinglePacket(
        packet,
        hostnameToIps: hostnameToIps,
        ipToHostname: ipToHostname,
        instanceToService: instanceToService,
        instanceToTarget: instanceToTarget,
      );
    }

    // Correlate SRV instance -> target hostname with service type (from PTR or SRV owner name)
    for (final entry in instanceToTarget.entries) {
      final instance = entry.key;
      final target = entry.value;
      final service =
          instanceToService[instance] ?? extractServiceType(instance);
      if (service != null) {
        hostnameToServices.putIfAbsent(target, () => <String>{}).add(service);
      }
    }

    // Build final IP -> MdnsHostInfo map
    final ipServices = <String, Set<String>>{};
    for (final entry in hostnameToServices.entries) {
      final ips = hostnameToIps[entry.key];
      if (ips == null) continue;
      for (final ip in ips) {
        ipServices.putIfAbsent(ip, () => <String>{}).addAll(entry.value);
      }
    }

    final allIps = <String>{...ipToHostname.keys, ...ipServices.keys};
    final result = <String, MdnsHostInfo>{};
    for (final ip in allIps) {
      final services = (ipServices[ip]?.toList() ?? <String>[])..sort();
      final info = MdnsHostInfo(
        hostname: ipToHostname[ip],
        services: services,
      );
      if (!info.isEmpty) {
        result[ip] = info;
      }
    }
    return result;
  }

  /// Extracts a canonical service type (e.g., `_sacn._udp`, `_ssh._tcp`) from a
  /// DNS-SD name such as `Console._sacn._udp.local` or `_sacn._udp.local`.
  static String? extractServiceType(String fqdn) {
    final labels = fqdn
        .toLowerCase()
        .split('.')
        .where((s) => s.isNotEmpty)
        .toList();
    for (var i = 0; i < labels.length - 1; i++) {
      final proto = labels[i + 1];
      if ((proto == '_udp' || proto == '_tcp') &&
          labels[i].startsWith('_') &&
          labels[i] != '_services' &&
          labels[i] != '_dns-sd') {
        return '${labels[i]}.$proto';
      }
    }
    return null;
  }

  /// Returns a concise, human-friendly badge label for well-known ProAV and
  /// network service types, falling back to the raw service identifier.
  static String friendlyServiceLabel(String service) {
    switch (service.toLowerCase()) {
      case '_sacn._udp':
        return 'sACN';
      case '_artnet._udp':
        return 'Art-Net';
      case '_netaudio-arc._udp':
      case '_netaudio-chan._udp':
      case '_netaudio-cmc._udp':
      case '_netaudio-dbc._udp':
        return 'Dante';
      case '_osc._udp':
        return 'OSC';
      case '_ndi._tcp':
        return 'NDI';
      case '_ssh._tcp':
        return 'SSH';
      case '_http._tcp':
        return 'HTTP';
      case '_https._tcp':
        return 'HTTPS';
      case '_smb._tcp':
        return 'SMB';
      case '_raop._tcp':
      case '_airplay._tcp':
        return 'AirPlay';
      default:
        return service;
    }
  }

  static void _parseSinglePacket(
    Uint8List data, {
    required Map<String, Set<String>> hostnameToIps,
    required Map<String, String> ipToHostname,
    required Map<String, String> instanceToService,
    required Map<String, String> instanceToTarget,
  }) {
    if (data.length < 12) return;
    final bd = ByteData.sublistView(data);
    final qdCount = bd.getUint16(4);
    final anCount = bd.getUint16(6);
    final nsCount = bd.getUint16(8);
    final arCount = bd.getUint16(10);

    var offset = 12;

    // Skip questions
    for (var i = 0; i < qdCount; i++) {
      final nameRes = _readName(data, offset);
      if (nameRes == null) return;
      offset = nameRes.nextOffset + 4; // QTYPE (2) + QCLASS (2)
      if (offset > data.length) return;
    }

    final rrCount = anCount + nsCount + arCount;
    for (var i = 0; i < rrCount; i++) {
      final nameRes = _readName(data, offset);
      if (nameRes == null) return;
      offset = nameRes.nextOffset;
      if (offset + 10 > data.length) return;

      final type = bd.getUint16(offset);
      final rdLength = bd.getUint16(offset + 8);
      final rdataOffset = offset + 10;
      if (rdataOffset + rdLength > data.length) return;

      final ownerName = nameRes.name;
      final ownerLower = ownerName.toLowerCase();

      if (type == 1 && rdLength == 4) {
        // A record (IPv4)
        final ip =
            '${data[rdataOffset]}.${data[rdataOffset + 1]}.${data[rdataOffset + 2]}.${data[rdataOffset + 3]}';
        if (ownerLower.isNotEmpty) {
          hostnameToIps.putIfAbsent(ownerLower, () => <String>{}).add(ip);
          ipToHostname.putIfAbsent(ip, () => ownerName);
        }
      } else if (type == 12) {
        // PTR record
        final ptrRes = _readName(data, rdataOffset);
        if (ptrRes != null && ptrRes.name.isNotEmpty) {
          final service =
              extractServiceType(ownerLower) ??
              extractServiceType(ptrRes.name.toLowerCase());
          if (service != null) {
            instanceToService[ptrRes.name.toLowerCase()] = service;
          }
        }
      } else if (type == 33 && rdLength >= 6) {
        // SRV record: priority (2), weight (2), port (2), target (domain name)
        final targetRes = _readName(data, rdataOffset + 6);
        if (targetRes != null && targetRes.name.isNotEmpty) {
          instanceToTarget[ownerLower] = targetRes.name.toLowerCase();
          final service = extractServiceType(ownerLower);
          if (service != null) {
            instanceToService.putIfAbsent(ownerLower, () => service);
          }
        }
      }

      offset = rdataOffset + rdLength;
    }
  }

  static ({String name, int nextOffset})? _readName(
    Uint8List data,
    int startOffset,
  ) {
    final labels = <String>[];
    var offset = startOffset;
    var jumped = false;
    var nextOffset = startOffset;
    var jumps = 0;

    while (offset < data.length) {
      final len = data[offset];
      if (len == 0) {
        if (!jumped) nextOffset = offset + 1;
        break;
      }
      if ((len & 0xC0) == 0xC0) {
        if (offset + 1 >= data.length) return null;
        if (!jumped) nextOffset = offset + 2;
        final pointer = ((len & 0x3F) << 8) | data[offset + 1];
        if (pointer >= data.length) return null;
        offset = pointer;
        jumped = true;
        jumps++;
        if (jumps > 16) return null; // Prevent infinite compression loops
      } else {
        offset++;
        if (offset + len > data.length) return null;
        labels.add(String.fromCharCodes(data, offset, offset + len));
        offset += len;
        if (!jumped) nextOffset = offset;
      }
    }

    return (name: labels.join('.'), nextOffset: nextOffset);
  }
}
