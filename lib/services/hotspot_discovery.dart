import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'network_utils.dart';

const int kDefaultDiscoveryPort = 45454;
const String kDiscoveryAppTag = 'han-transfer';

class DiscoveredDevice {
  const DiscoveredDevice({
    required this.id,
    required this.name,
    required this.ip,
    required this.port,
    required this.fileCount,
    required this.lastSeen,
  });

  final String id;
  final String name;
  final String ip;
  final int port;
  final int fileCount;
  final DateTime lastSeen;

  String get address => '$ip:$port';
}

/// Broadcasts this device's Hotspot Share server presence over UDP LAN/Hotspot.
class HotspotDiscoveryBroadcaster {
  HotspotDiscoveryBroadcaster({
    required this.sessionId,
    required this.getDeviceName,
    required this.getIp,
    required this.getServerPort,
    required this.getFileCount,
    this.discoveryPort = kDefaultDiscoveryPort,
    this.interval = const Duration(milliseconds: 1500),
    this.overrideTargets,
  });

  final String sessionId;
  final String Function() getDeviceName;
  final String? Function() getIp;
  final int Function() getServerPort;
  final int Function() getFileCount;
  final int discoveryPort;
  final Duration interval;

  /// Optional explicit target addresses (useful in unit tests).
  final List<InternetAddress>? overrideTargets;

  RawDatagramSocket? _socket;
  Timer? _timer;

  bool get isRunning => _socket != null;

  Future<void> start() async {
    if (_socket != null) return;
    _socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    _socket!.broadcastEnabled = true;

    await _sendBeacon();
    _timer = Timer.periodic(interval, (_) {
      _sendBeacon();
    });
  }

  Future<void> _sendBeacon() async {
    final socket = _socket;
    final serverPort = getServerPort();
    if (socket == null || serverPort <= 0) return;

    final ip = getIp() ?? '';
    final payload = jsonEncode({
      'app': kDiscoveryAppTag,
      'v': 1,
      'id': sessionId,
      'name': getDeviceName().trim().isEmpty ? 'Hotspot Share' : getDeviceName().trim(),
      'ip': ip,
      'port': serverPort,
      'fileCount': getFileCount(),
    });
    final bytes = utf8.encode(payload);

    final targets = overrideTargets ?? await _computeBroadcastTargets(ip);
    for (final target in targets) {
      try {
        socket.send(bytes, target, discoveryPort);
      } catch (_) {
        // Ignore individual interface send errors
      }
    }
  }

  Future<List<InternetAddress>> _computeBroadcastTargets(String selectedIp) async {
    final seen = <String>{'255.255.255.255'};
    void addSubnetBroadcast(String ipv4) {
      final parts = ipv4.split('.');
      if (parts.length == 4) {
        seen.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
      }
    }

    if (selectedIp.isNotEmpty) {
      addSubnetBroadcast(selectedIp);
    }
    try {
      final candidates = await NetworkUtils.getLocalIpCandidates();
      for (final c in candidates) {
        addSubnetBroadcast(c.ip);
      }
    } catch (_) {}

    return seen.map((addr) => InternetAddress(addr)).toList();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _socket?.close();
    _socket = null;
  }
}

/// Listens for UDP discovery beacons from nearby Hotspot Share senders.
class HotspotDiscoveryListener {
  HotspotDiscoveryListener({
    required this.onDevicesChanged,
    this.discoveryPort = kDefaultDiscoveryPort,
    this.staleTimeout = const Duration(seconds: 6),
    this.ignoreSessionId,
  });

  final void Function(List<DiscoveredDevice> devices) onDevicesChanged;
  final int discoveryPort;
  final Duration staleTimeout;
  final String? ignoreSessionId;

  RawDatagramSocket? _socket;
  Timer? _pruneTimer;
  final Map<String, DiscoveredDevice> _devices = {};

  bool get isListening => _socket != null;
  int get boundPort => _socket?.port ?? 0;

  Future<void> start() async {
    if (_socket != null) return;
    try {
      _socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
        reusePort: Platform.isAndroid || Platform.isIOS || Platform.isMacOS || Platform.isLinux,
      );
    } on SocketException {
      _socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
      );
    }
    _socket!.broadcastEnabled = true;

    _socket!.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = _socket?.receive();
      if (datagram == null) return;
      _handleDatagram(datagram);
    });

    _pruneTimer = Timer.periodic(const Duration(seconds: 2), (_) => _pruneStale());
  }

  void _handleDatagram(Datagram datagram) {
    try {
      final text = utf8.decode(datagram.data);
      final map = jsonDecode(text);
      if (map is! Map<String, dynamic>) return;
      if (map['app'] != kDiscoveryAppTag) return;

      final id = map['id']?.toString() ?? '';
      if (id.isEmpty || id == ignoreSessionId) return;

      final declaredIp = (map['ip']?.toString() ?? '').trim();
      final resolvedIp = declaredIp.isNotEmpty ? declaredIp : datagram.address.address;
      final port = (map['port'] as num?)?.toInt() ?? 0;
      if (resolvedIp.isEmpty || port <= 0) return;

      final device = DiscoveredDevice(
        id: id,
        name: (map['name']?.toString() ?? 'Hotspot Share').trim(),
        ip: resolvedIp,
        port: port,
        fileCount: (map['fileCount'] as num?)?.toInt() ?? 0,
        lastSeen: DateTime.now(),
      );

      _devices[id] = device;
      _emit();
    } catch (_) {
      // Ignore malformed UDP packets on the LAN
    }
  }

  void _pruneStale() {
    final now = DateTime.now();
    final before = _devices.length;
    _devices.removeWhere((_, d) => now.difference(d.lastSeen) > staleTimeout);
    if (_devices.length != before) {
      _emit();
    }
  }

  void _emit() {
    final sorted = _devices.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    onDevicesChanged(sorted);
  }

  void clear() {
    _devices.clear();
    _emit();
  }

  void stop() {
    _pruneTimer?.cancel();
    _pruneTimer = null;
    _socket?.close();
    _socket = null;
  }
}
