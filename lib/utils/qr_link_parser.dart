class ScannedShareTarget {
  const ScannedShareTarget({
    required this.address,
    required this.pin,
  });

  /// Host and port string, e.g. `192.168.43.1:8080`.
  final String address;

  /// Optional 4-digit PIN extracted from query parameters.
  final String pin;
}

/// Parses a Hotspot Share QR URL such as `http://192.168.43.1:8080/?pin=4821`.
/// Returns `null` if the string does not contain a valid host.
ScannedShareTarget? parseHotspotQr(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;

  final normalized = (trimmed.startsWith('http://') || trimmed.startsWith('https://'))
      ? trimmed
      : 'http://$trimmed';

  final uri = Uri.tryParse(normalized);
  if (uri == null || uri.host.isEmpty) return null;

  final address = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
  final pin = (uri.queryParameters['pin'] ?? '').trim();
  return ScannedShareTarget(address: address, pin: pin);
}
