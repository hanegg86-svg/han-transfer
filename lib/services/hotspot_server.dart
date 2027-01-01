import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import '../models/shared_file_item.dart';

class HotspotServer {
  HotspotServer({
    required this.receiveDirectory,
    this.onTransferEvent,
  });

  final Directory receiveDirectory;
  final void Function(String message)? onTransferEvent;

  HttpServer? _server;
  final List<SharedFileItem> _sharedFiles = [];
  String _pin = _generatePin();

  bool get isRunning => _server != null;
  int get port => _server?.port ?? 0;
  String get pin => _pin;
  List<SharedFileItem> get sharedFiles => List.unmodifiable(_sharedFiles);

  static String _generatePin() {
    final rand = Random.secure();
    return (1000 + rand.nextInt(9000)).toString();
  }

  void regeneratePin() {
    _pin = _generatePin();
  }

  void addFiles(List<SharedFileItem> items) {
    final existingPaths = _sharedFiles.map((e) => e.path).toSet();
    for (final item in items) {
      if (!existingPaths.contains(item.path)) {
        _sharedFiles.add(item);
        existingPaths.add(item.path);
      }
    }
  }

  void removeFile(String id) {
    _sharedFiles.removeWhere((f) => f.id == id);
  }

  void clearFiles() {
    _sharedFiles.clear();
  }

  Future<int> start({int preferredPort = 8080}) async {
    if (_server != null) return _server!.port;

    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, preferredPort);
    } on SocketException {
      // Fallback to any available ephemeral port if 8080 is busy
      _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }

    _server!.listen(
      _handleRequest,
      onError: (Object error) {
        onTransferEvent?.call('Server error: $error');
      },
    );
    return _server!.port;
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }

  bool _isAuthorized(HttpRequest req) {
    final supplied = req.uri.queryParameters['pin'] ?? req.headers.value('x-pin');
    return supplied == _pin;
  }

  Future<void> _handleRequest(HttpRequest request) async {
    // Allow local cross-origin requests if needed
    request.response.headers
      ..set('Access-Control-Allow-Origin', '*')
      ..set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
      ..set('Access-Control-Allow-Headers', 'Content-Type, x-pin');

    if (request.method == 'OPTIONS') {
      request.response.statusCode = HttpStatus.noContent;
      await request.response.close();
      return;
    }

    final segments = request.uri.pathSegments;

    try {
      if (request.method == 'GET' && segments.isEmpty) {
        await _serveWebUi(request);
        return;
      }

      if (request.method == 'GET' &&
          segments.length == 2 &&
          segments[0] == 'api' &&
          segments[1] == 'files') {
        if (!_isAuthorized(request)) {
          await _sendJson(request, HttpStatus.unauthorized, {'error': 'Invalid PIN'});
          return;
        }
        await _sendJson(request, HttpStatus.ok, {
          'files': _sharedFiles.map((f) => f.toJson()).toList(),
        });
        return;
      }

      if (request.method == 'GET' &&
          segments.length == 2 &&
          segments[0] == 'download') {
        if (!_isAuthorized(request)) {
          await _sendJson(request, HttpStatus.unauthorized, {'error': 'Invalid PIN'});
          return;
        }
        await _serveFileDownload(request, segments[1]);
        return;
      }

      if (request.method == 'POST' &&
          segments.length == 1 &&
          segments[0] == 'upload') {
        if (!_isAuthorized(request)) {
          await _sendJson(request, HttpStatus.unauthorized, {'error': 'Invalid PIN'});
          return;
        }
        await _handleFileUpload(request);
        return;
      }

      await _sendJson(request, HttpStatus.notFound, {'error': 'Not found'});
    } catch (e) {
      try {
        await _sendJson(
          request,
          HttpStatus.internalServerError,
          {'error': e.toString()},
        );
      } catch (_) {}
    }
  }

  Future<void> _serveFileDownload(HttpRequest request, String id) async {
    final index = _sharedFiles.indexWhere((f) => f.id == id);
    if (index == -1) {
      await _sendJson(request, HttpStatus.notFound, {'error': 'File not found'});
      return;
    }

    final item = _sharedFiles[index];
    final file = File(item.path);
    if (!await file.exists()) {
      await _sendJson(request, HttpStatus.notFound, {'error': 'File missing on disk'});
      return;
    }

    final length = await file.length();
    final encodedName = Uri.encodeComponent(item.name);

    request.response.statusCode = HttpStatus.ok;
    request.response.headers
      ..contentType = ContentType.binary
      ..contentLength = length
      ..set(
        'Content-Disposition',
        "attachment; filename=\"${_asciiFallback(item.name)}\"; filename*=UTF-8''$encodedName",
      );

    onTransferEvent?.call('กำลังส่งไฟล์: ${item.name}');
    await file.openRead().pipe(request.response);
    item.downloadCount += 1;
    onTransferEvent?.call('ส่งไฟล์เสร็จแล้ว: ${item.name}');
  }

  Future<void> _handleFileUpload(HttpRequest request) async {
    final rawName = request.uri.queryParameters['name'] ?? 'received_${DateTime.now().millisecondsSinceEpoch}.bin';
    final safeName = p.basename(rawName).replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');

    if (!await receiveDirectory.exists()) {
      await receiveDirectory.create(recursive: true);
    }

    var targetPath = p.join(receiveDirectory.path, safeName);
    var counter = 1;
    while (await File(targetPath).exists()) {
      final base = p.basenameWithoutExtension(safeName);
      final ext = p.extension(safeName);
      targetPath = p.join(receiveDirectory.path, '${base}_$counter$ext');
      counter++;
    }

    final outFile = File(targetPath);
    final sink = outFile.openWrite();
    int totalBytes = 0;

    onTransferEvent?.call('กำลังรับไฟล์: $safeName');
    await for (final chunk in request) {
      totalBytes += chunk.length;
      sink.add(chunk);
    }
    await sink.flush();
    await sink.close();

    onTransferEvent?.call('รับไฟล์สำเร็จ: ${p.basename(targetPath)} (${formatBytes(totalBytes)})');
    await _sendJson(request, HttpStatus.ok, {
      'savedAs': p.basename(targetPath),
      'size': totalBytes,
    });
  }

  Future<void> _serveWebUi(HttpRequest request) async {
    final suppliedPin = request.uri.queryParameters['pin'] ?? '';
    final isAuthed = suppliedPin == _pin;

    final fileRows = _sharedFiles.map((f) {
      final safeName = const HtmlEscape().convert(f.name);
      final url = '/download/${Uri.encodeComponent(f.id)}?pin=${Uri.encodeComponent(_pin)}';
      return '''
        <div class="card">
          <div>
            <div class="name">$safeName</div>
            <div class="meta">${formatBytes(f.size)}</div>
          </div>
          <a class="btn" href="$url">ดาวน์โหลด</a>
        </div>
      ''';
    }).join();

    final bodyHtml = isAuthed
        ? '''
          <h2>ไฟล์ที่แชร์อยู่ (${_sharedFiles.length})</h2>
          ${_sharedFiles.isEmpty ? '<p class="muted">ยังไม่มีไฟล์ที่เลือกไว้ฝั่งผู้ส่ง</p>' : fileRows}
          <hr />
          <h2>ส่งไฟล์กลับไปยังเครื่องนี้</h2>
          <input type="file" id="upFile" />
          <button class="btn" onclick="uploadFile()">อัปโหลด</button>
          <p id="status" class="muted"></p>
          <script>
            async function uploadFile() {
              const input = document.getElementById('upFile');
              const status = document.getElementById('status');
              if (!input.files.length) return;
              const f = input.files[0];
              status.textContent = 'กำลังส่ง ' + f.name + '...';
              const res = await fetch('/upload?pin=${Uri.encodeComponent(_pin)}&name=' + encodeURIComponent(f.name), {
                method: 'POST',
                body: f
              });
              if (res.ok) {
                const data = await res.json();
                status.textContent = 'ส่งสำเร็จ: ' + data.savedAs;
              } else {
                status.textContent = 'ส่งไม่สำเร็จ (' + res.status + ')';
              }
            }
          </script>
        '''
        : '''
          <h2>กรอกรหัส PIN 4 หลัก</h2>
          <form method="GET" action="/">
            <input name="pin" maxlength="4" placeholder="เช่น 1234" required />
            <button class="btn" type="submit">เข้าใช้งาน</button>
          </form>
        ''';

    final html = '''
<!DOCTYPE html>
<html lang="th">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>Hotspot Share</title>
  <style>
    body { font-family: system-ui, sans-serif; background: #0f172a; color: #f8fafc; max-width: 600px; margin: 0 auto; padding: 20px; }
    .card { display: flex; justify-content: space-between; align-items: center; gap: 12px; background: #1e293b; padding: 12px 14px; border-radius: 12px; margin-bottom: 10px; }
    .name { font-weight: 600; word-break: break-all; }
    .meta, .muted { color: #94a3b8; font-size: 13px; }
    .btn { display: inline-block; background: #38bdf8; color: #082f49; text-decoration: none; font-weight: 700; padding: 8px 14px; border-radius: 8px; border: none; cursor: pointer; }
    input { padding: 8px 10px; border-radius: 8px; border: 1px solid #334155; background: #1e293b; color: #fff; margin-right: 8px; }
    hr { border: none; border-top: 1px solid #334155; margin: 24px 0; }
  </style>
</head>
<body>
  <h1>Hotspot Share</h1>
  $bodyHtml
</body>
</html>
''';

    request.response.statusCode = HttpStatus.ok;
    request.response.headers.contentType = ContentType.html;
    request.response.write(html);
    await request.response.close();
  }

  Future<void> _sendJson(
    HttpRequest request,
    int statusCode,
    Map<String, dynamic> payload,
  ) async {
    request.response.statusCode = statusCode;
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode(payload));
    await request.response.close();
  }

  String _asciiFallback(String name) {
    final cleaned = name.replaceAll(RegExp(r'[^\x20-\x7E]'), '_');
    return cleaned.isEmpty ? 'file' : cleaned;
  }
}
