import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../models/shared_file_item.dart';

class HotspotClient {
  HotspotClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  String _normalizeBaseUrl(String rawUrl) {
    var trimmed = rawUrl.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  Future<List<RemoteFileItem>> fetchFiles({
    required String baseUrl,
    required String pin,
  }) async {
    final normalized = _normalizeBaseUrl(baseUrl);
    final uri = Uri.parse('$normalized/api/files').replace(
      queryParameters: {'pin': pin.trim()},
    );

    final response = await _client.get(uri).timeout(const Duration(seconds: 8));
    if (response.statusCode == HttpStatus.unauthorized) {
      throw Exception('รหัส PIN ไม่ถูกต้อง');
    }
    if (response.statusCode != HttpStatus.ok) {
      throw Exception('เชื่อมต่อไม่สำเร็จ (HTTP ${response.statusCode})');
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final list = decoded['files'] as List<dynamic>? ?? [];
    return list
        .map((e) => RemoteFileItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Streams a remote file directly to disk without buffering the full file in RAM.
  Future<File> downloadFile({
    required String baseUrl,
    required String pin,
    required RemoteFileItem fileItem,
    required Directory saveDirectory,
    void Function(int receivedBytes, int totalBytes)? onProgress,
  }) async {
    final normalized = _normalizeBaseUrl(baseUrl);
    final uri = Uri.parse(
      '$normalized/download/${Uri.encodeComponent(fileItem.id)}',
    ).replace(queryParameters: {'pin': pin.trim()});

    final request = http.Request('GET', uri);
    final streamedResponse = await _client.send(request);

    if (streamedResponse.statusCode != HttpStatus.ok) {
      throw Exception('ดาวน์โหลดไม่สำเร็จ (HTTP ${streamedResponse.statusCode})');
    }

    if (!await saveDirectory.exists()) {
      await saveDirectory.create(recursive: true);
    }

    final safeName = p.basename(fileItem.name).replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    var targetPath = p.join(saveDirectory.path, safeName);
    var counter = 1;
    while (await File(targetPath).exists()) {
      final base = p.basenameWithoutExtension(safeName);
      final ext = p.extension(safeName);
      targetPath = p.join(saveDirectory.path, '${base}_$counter$ext');
      counter++;
    }

    final total = streamedResponse.contentLength ?? fileItem.size;
    final outFile = File(targetPath);
    final sink = outFile.openWrite();
    int received = 0;

    try {
      await for (final chunk in streamedResponse.stream) {
        received += chunk.length;
        sink.add(chunk);
        onProgress?.call(received, total);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    return outFile;
  }

  void dispose() {
    _client.close();
  }
}
