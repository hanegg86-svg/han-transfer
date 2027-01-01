import 'dart:io';

class NetworkInterfaceCandidate {
  const NetworkInterfaceCandidate({
    required this.interfaceName,
    required this.ip,
    required this.priority,
  });

  final String interfaceName;
  final String ip;
  final int priority;
}

class NetworkUtils {
  /// Returns local IPv4 addresses sorted by likelihood of being a Hotspot or Wi-Fi interface.
  static Future<List<NetworkInterfaceCandidate>> getLocalIpCandidates() async {
    final interfaces = await NetworkInterface.list(
      includeLoopback: false,
      type: InternetAddressType.IPv4,
    );

    final candidates = <NetworkInterfaceCandidate>[];
    for (final iface in interfaces) {
      final name = iface.name.toLowerCase();
      for (final addr in iface.addresses) {
        final ip = addr.address;
        if (ip.startsWith('127.') || ip.startsWith('169.254.')) continue;

        int priority = 50;
        // Common Android/iOS Hotspot subnets & interfaces
        if (ip.startsWith('192.168.43.') ||
            ip.startsWith('192.168.137.') ||
            ip.startsWith('172.20.10.')) {
          priority = 100;
        } else if (name.contains('ap') ||
            name.contains('bridge') ||
            name.contains('swlan')) {
          priority = 95;
        } else if (name.contains('wlan') || name.contains('en0')) {
          priority = 85;
        } else if (ip.startsWith('192.168.')) {
          priority = 75;
        } else if (ip.startsWith('10.')) {
          priority = 65;
        }

        candidates.add(
          NetworkInterfaceCandidate(
            interfaceName: iface.name,
            ip: ip,
            priority: priority,
          ),
        );
      }
    }

    candidates.sort((a, b) => b.priority.compareTo(a.priority));
    return candidates;
  }

  static Future<String?> getBestLocalIp() async {
    final candidates = await getLocalIpCandidates();
    if (candidates.isEmpty) return null;
    return candidates.first.ip;
  }
}
