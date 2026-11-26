import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'platform_service.dart';

const String kGoogleCastServiceType = '_googlecast._tcp.local';
const String kAirPlayServiceType = '_airplay._tcp.local';

class MdnsParsedRecords {
  /// instanceName (lowercase) -> serviceType ('chromecast' | 'airplay')
  final Map<String, String> ptrInstances;

  /// instanceName (lowercase) -> display name from PTR prefix
  final Map<String, String> ptrDisplayNames;

  /// instanceName (lowercase) -> (targetHost, port)
  final Map<String, ({String target, int port})> srvRecords;

  /// instanceName (lowercase) -> TXT key/value map
  final Map<String, Map<String, String>> txtRecords;

  /// hostTarget (lowercase) -> IPv4 address string
  final Map<String, String> aRecords;

  const MdnsParsedRecords({
    required this.ptrInstances,
    required this.ptrDisplayNames,
    required this.srvRecords,
    required this.txtRecords,
    required this.aRecords,
  });

  List<DiscoveredCastDevice> buildDevices({String? fallbackIp}) {
    final instances = <String>{
      ...ptrInstances.keys,
      ...srvRecords.keys,
      ...txtRecords.keys,
    };
    final out = <DiscoveredCastDevice>[];
    for (final instKey in instances) {
      final lower = instKey.toLowerCase();
      final isCast = lower.contains('_googlecast._tcp') ||
          ptrInstances[instKey] == 'chromecast';
      final isAirPlay = lower.contains('_airplay._tcp') ||
          ptrInstances[instKey] == 'airplay';
      if (!isCast && !isAirPlay) continue;

      final proto = isCast ? 'chromecast' : 'airplay';
      final txt = txtRecords[instKey] ?? const <String, String>{};
      final srv = srvRecords[instKey];
      final targetKey = srv?.target.toLowerCase();
      final host = (targetKey != null ? aRecords[targetKey] : null) ??
          fallbackIp ??
          '';
      if (host.isEmpty) continue;

      final rawInstancePrefix = (ptrDisplayNames[instKey] ??
              instKey.split('.').first)
          .replaceAll(RegExp(r'-[0-9a-fA-F]{16,}$'), '')
          .replaceAll('-', ' ')
          .trim();

      final friendlyName =
          (txt['fn'] ?? txt['n'] ?? '').trim().isNotEmpty
              ? (txt['fn'] ?? txt['n']!).trim()
              : (rawInstancePrefix.isNotEmpty
                  ? rawInstancePrefix
                  : (isCast ? 'Chromecast ($host)' : 'AirPlay TV ($host)'));

      final model = (txt['md'] ?? txt['model'] ?? '').trim();
      final id = (txt['id'] ?? txt['deviceid'] ?? '$proto:$host:${srv?.port ?? 0}')
          .trim();

      out.add(
        DiscoveredCastDevice(
          id: id,
          name: friendlyName,
          model: model,
          host: host,
          port: srv?.port ?? (isCast ? 8009 : 7000),
          protocol: proto,
        ),
      );
    }
    return out;
  }
}

/// Pure-Dart RFC 1035 / RFC 6763 mDNS DNS-SD scanner for Chromecast (`_googlecast._tcp`)
/// and AirPlay (`_airplay._tcp`) receivers on the local subnet. Zero external packages.
class MdnsCastScanner {
  static const String _mdnsMulticastIp = '224.0.0.251';
  static const int _mdnsPort = 5353;

  static Uint8List buildPtrQueryPacket(
    List<String> serviceNames, {
    bool unicastResponse = true,
  }) {
    final bb = BytesBuilder(copy: false);
    // Transaction ID = 0, Flags = 0 (standard query)
    bb.add(const [0, 0, 0, 0]);
    // QDCOUNT
    final qd = serviceNames.length;
    bb.add([(qd >> 8) & 0xFF, qd & 0xFF]);
    // ANCOUNT, NSCOUNT, ARCOUNT = 0
    bb.add(const [0, 0, 0, 0, 0, 0]);

    for (final svc in serviceNames) {
      final clean = svc.endsWith('.') ? svc.substring(0, svc.length - 1) : svc;
      for (final label in clean.split('.')) {
        final bytes = utf8.encode(label);
        if (bytes.isEmpty || bytes.length > 63) continue;
        bb.addByte(bytes.length);
        bb.add(bytes);
      }
      bb.addByte(0);
      // QTYPE = PTR (12)
      bb.add(const [0x00, 0x0C]);
      // QCLASS = IN (1) + optional QU unicast-response bit (0x8001 vs 0x0001)
      bb.add(unicastResponse ? const [0x80, 0x01] : const [0x00, 0x01]);
    }
    return bb.toBytes();
  }

  /// Rejects loopback, cellular (`rmnet`, `ccmni`, `pdp_ip`), VPN (`tun`, `wg`,
  /// `utun`, `tailscale`), and virtual container bridges so mDNS probes only
  /// hit real LAN Wi-Fi / Ethernet adapters.
  static bool isEligibleLanInterfaceName(String name) {
    final lower = name.trim().toLowerCase();
    if (lower.isEmpty || lower == 'lo') return false;
    const blockedPrefixes = [
      'rmnet',
      'ccmni',
      'pdp_ip',
      'tun',
      'tap',
      'utun',
      'wg',
      'tailscale',
      'docker',
      'veth',
      'br-',
      'virbr',
    ];
    for (final prefix in blockedPrefixes) {
      if (lower.startsWith(prefix)) return false;
    }
    return true;
  }

  /// Returns true when [ip] is a routable non-loopback, non-link-local IPv4 address.
  static bool isUsableLanIpv4(String ip) {
    final trimmed = ip.trim();
    if (trimmed.isEmpty) return false;
    final parts = trimmed.split('.');
    if (parts.length != 4) return false;
    final a = int.tryParse(parts[0]);
    final b = int.tryParse(parts[1]);
    final c = int.tryParse(parts[2]);
    final d = int.tryParse(parts[3]);
    if (a == null || b == null || c == null || d == null) return false;
    if (a == 127 || a == 0) return false;
    if (a == 169 && b == 254) return false;
    return true;
  }

  static ({String name, int nextOffset})? _readDnsName(
    Uint8List data,
    int startOffset,
  ) {
    final labels = <String>[];
    var offset = startOffset;
    var jumped = false;
    var afterPointer = startOffset;
    var hops = 0;

    while (offset < data.length && hops < 24) {
      hops++;
      final len = data[offset];
      if (len == 0) {
        if (!jumped) afterPointer = offset + 1;
        return (name: labels.join('.'), nextOffset: afterPointer);
      }
      if ((len & 0xC0) == 0xC0) {
        if (offset + 1 >= data.length) return null;
        final ptr = ((len & 0x3F) << 8) | data[offset + 1];
        if (!jumped) {
          afterPointer = offset + 2;
          jumped = true;
        }
        offset = ptr;
        continue;
      }
      offset++;
      if (offset + len > data.length) return null;
      labels.add(utf8.decode(data.sublist(offset, offset + len), allowMalformed: true));
      offset += len;
    }
    return null;
  }

  static int _readUint16(Uint8List d, int off) =>
      (d[off] << 8) | d[off + 1];

  /// Decodes an RFC 1035/6763 mDNS packet into PTR/SRV/TXT/A tables.
  static MdnsParsedRecords parsePacket(Uint8List data) {
    final ptrInstances = <String, String>{};
    final ptrDisplayNames = <String, String>{};
    final srvRecords = <String, ({String target, int port})>{};
    final txtRecords = <String, Map<String, String>>{};
    final aRecords = <String, String>{};

    if (data.length < 12) {
      return MdnsParsedRecords(
        ptrInstances: ptrInstances,
        ptrDisplayNames: ptrDisplayNames,
        srvRecords: srvRecords,
        txtRecords: txtRecords,
        aRecords: aRecords,
      );
    }

    final qdCount = _readUint16(data, 4);
    final totalRecords =
        _readUint16(data, 6) + _readUint16(data, 8) + _readUint16(data, 10);

    var off = 12;
    for (var i = 0; i < qdCount; i++) {
      final n = _readDnsName(data, off);
      if (n == null) break;
      off = n.nextOffset + 4;
      if (off > data.length) break;
    }

    for (var i = 0; i < totalRecords; i++) {
      if (off >= data.length) break;
      final nameRes = _readDnsName(data, off);
      if (nameRes == null) break;
      off = nameRes.nextOffset;
      if (off + 10 > data.length) break;

      final rrType = _readUint16(data, off);
      final rdLen = _readUint16(data, off + 8);
      off += 10;
      if (off + rdLen > data.length) break;

      final rrName = nameRes.name.toLowerCase();
      final rdataEnd = off + rdLen;

      switch (rrType) {
        case 12: // PTR
          final target = _readDnsName(data, off);
          if (target != null && target.name.isNotEmpty) {
            final instKey = target.name.toLowerCase();
            if (rrName.contains('_googlecast._tcp')) {
              ptrInstances[instKey] = 'chromecast';
            } else if (rrName.contains('_airplay._tcp')) {
              ptrInstances[instKey] = 'airplay';
            }
            final rawDisplay = target.name.split('.').first;
            if (rawDisplay.isNotEmpty) {
              ptrDisplayNames[instKey] = rawDisplay;
            }
          }
          break;

        case 33: // SRV
          if (rdLen >= 6) {
            final port = _readUint16(data, off + 4);
            final target = _readDnsName(data, off + 6);
            if (target != null && target.name.isNotEmpty) {
              srvRecords[rrName] = (
                target: target.name.toLowerCase(),
                port: port,
              );
            }
          }
          break;

        case 16: // TXT
          final kv = txtRecords.putIfAbsent(rrName, () => <String, String>{});
          var p = off;
          while (p < rdataEnd) {
            final segLen = data[p++];
            if (p + segLen > rdataEnd) break;
            final entry = utf8.decode(
              data.sublist(p, p + segLen),
              allowMalformed: true,
            );
            p += segLen;
            final eq = entry.indexOf('=');
            if (eq > 0) {
              final k = entry.substring(0, eq).trim().toLowerCase();
              final v = entry.substring(eq + 1).trim();
              kv[k] = v;
            }
          }
          break;

        case 1: // A
          if (rdLen == 4) {
            aRecords[rrName] =
                '${data[off]}.${data[off + 1]}.${data[off + 2]}.${data[off + 3]}';
          }
          break;
      }
      off = rdataEnd;
    }

    return MdnsParsedRecords(
      ptrInstances: ptrInstances,
      ptrDisplayNames: ptrDisplayNames,
      srvRecords: srvRecords,
      txtRecords: txtRecords,
      aRecords: aRecords,
    );
  }

  /// Broadcasts DNS-SD PTR probes for Chromecast & AirPlay over UDP `224.0.0.251:5353`
  /// and aggregates responding LAN devices.
  static Future<List<DiscoveredCastDevice>> scan({
    Duration timeout = const Duration(milliseconds: 1700),
  }) async {
    if (!kIsWeb && Platform.environment['FLUTTER_TEST'] == 'true') {
      return const [];
    }
    final ptrInstances = <String, String>{};
    final ptrDisplayNames = <String, String>{};
    final srvRecords = <String, ({String target, int port})>{};
    final txtRecords = <String, Map<String, String>>{};
    final aRecords = <String, String>{};
    final senderIps = <String, String>{};

    final sockets = <RawDatagramSocket>[];
    final mcastAddr = InternetAddress(_mdnsMulticastIp);

    var eligibleNics = <NetworkInterface>[];
    try {
      final allNics = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      eligibleNics = allNics.where((nic) {
        if (!isEligibleLanInterfaceName(nic.name)) return false;
        return nic.addresses.any((a) => isUsableLanIpv4(a.address));
      }).toList();
    } catch (_) {}

    Future<void> bindSocket(int port) async {
      try {
        final s = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          port,
          reuseAddress: true,
          reusePort: port == _mdnsPort && !Platform.isWindows,
        );
        s.multicastHops = 255;
        for (final nic in eligibleNics) {
          try {
            s.joinMulticast(mcastAddr, nic);
          } catch (_) {}
        }
        try {
          s.joinMulticast(mcastAddr);
        } catch (_) {}
        s.listen((ev) {
          if (ev != RawSocketEvent.read) return;
          while (true) {
            final dgram = s.receive();
            if (dgram == null) break;
            final parsed = parsePacket(dgram.data);
            final ip = dgram.address.address;
            final usableSender = isUsableLanIpv4(ip);
            ptrInstances.addAll(parsed.ptrInstances);
            ptrDisplayNames.addAll(parsed.ptrDisplayNames);
            srvRecords.addAll(parsed.srvRecords);
            aRecords.addAll(parsed.aRecords);
            for (final e in parsed.txtRecords.entries) {
              txtRecords.putIfAbsent(e.key, () => <String, String>{}).addAll(e.value);
              if (usableSender) senderIps[e.key] = ip;
            }
            if (usableSender) {
              for (final k in parsed.ptrInstances.keys) {
                senderIps.putIfAbsent(k, () => ip);
              }
              for (final k in parsed.srvRecords.keys) {
                senderIps.putIfAbsent(k, () => ip);
              }
            }
          }
        });
        sockets.add(s);
      } catch (_) {}
    }

    await bindSocket(_mdnsPort);
    await bindSocket(0);

    if (sockets.isEmpty) return const [];

    final queryQu = buildPtrQueryPacket(
      const [kGoogleCastServiceType, kAirPlayServiceType],
      unicastResponse: true,
    );
    final queryQm = buildPtrQueryPacket(
      const [kGoogleCastServiceType, kAirPlayServiceType],
      unicastResponse: false,
    );

    void sendQueries() {
      for (final s in sockets) {
        try {
          s.send(queryQu, mcastAddr, _mdnsPort);
        } catch (_) {}
        try {
          s.send(queryQm, mcastAddr, _mdnsPort);
        } catch (_) {}
      }
    }

    sendQueries();
    final retryTimer = Timer(const Duration(milliseconds: 450), sendQueries);
    await Future<void>.delayed(timeout);
    retryTimer.cancel();

    for (final s in sockets) {
      try {
        s.close();
      } catch (_) {}
    }

    final merged = MdnsParsedRecords(
      ptrInstances: ptrInstances,
      ptrDisplayNames: ptrDisplayNames,
      srvRecords: srvRecords,
      txtRecords: txtRecords,
      aRecords: aRecords,
    );

    final rawList = merged.buildDevices();
    // Backfill host IP from the UDP source IP when responders omit A record in additional section
    if (senderIps.isEmpty) return rawList;

    final outById = <String, DiscoveredCastDevice>{};
    for (final dev in rawList) {
      outById[dev.id] = dev;
    }

    final allInst = <String>{
      ...ptrInstances.keys,
      ...srvRecords.keys,
      ...txtRecords.keys,
    };
    for (final inst in allInst) {
      final partial = MdnsParsedRecords(
        ptrInstances: {if (ptrInstances.containsKey(inst)) inst: ptrInstances[inst]!},
        ptrDisplayNames: {
          if (ptrDisplayNames.containsKey(inst)) inst: ptrDisplayNames[inst]!,
        },
        srvRecords: {if (srvRecords.containsKey(inst)) inst: srvRecords[inst]!},
        txtRecords: {if (txtRecords.containsKey(inst)) inst: txtRecords[inst]!},
        aRecords: aRecords,
      ).buildDevices(fallbackIp: senderIps[inst]);
      for (final d in partial) {
        outById.putIfAbsent(d.id, () => d);
      }
    }

    final list = outById.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }
}
