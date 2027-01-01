import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hotspot_share/models/shared_file_item.dart';
import 'package:hotspot_share/services/hotspot_client.dart';
import 'package:hotspot_share/services/hotspot_discovery.dart';
import 'package:hotspot_share/services/hotspot_server.dart';
import 'package:hotspot_share/utils/qr_link_parser.dart';
import 'package:path/path.dart' as p;

void main() {
  test('HotspotServer and HotspotClient transfer files with PIN verification', () async {
    final tempRoot = await Directory.systemTemp.createTemp('hotspot_share_test_');
    final sourceFile = File(p.join(tempRoot.path, 'hello_ไทย.txt'));
    const payload = 'สวัสดี Hotspot Share! ส่งไฟล์ข้ามมือถือผ่านวง LAN ได้สำเร็จ';
    await sourceFile.writeAsString(payload);

    final receiveDir = Directory(p.join(tempRoot.path, 'received'));
    final downloadDir = Directory(p.join(tempRoot.path, 'downloaded'));

    final server = HotspotServer(receiveDirectory: receiveDir);
    final client = HotspotClient();

    try {
      final port = await server.start(preferredPort: 0);
      final baseUrl = 'http://127.0.0.1:$port';

      server.addFiles([
        SharedFileItem(
          id: 'file1',
          name: p.basename(sourceFile.path),
          path: sourceFile.path,
          size: await sourceFile.length(),
        ),
      ]);

      // Wrong PIN should be rejected
      await expectLater(
        () => client.fetchFiles(baseUrl: baseUrl, pin: '0000'),
        throwsException,
      );

      // Correct PIN returns shared file list
      final files = await client.fetchFiles(baseUrl: baseUrl, pin: server.pin);
      expect(files, hasLength(1));
      expect(files.first.name, 'hello_ไทย.txt');

      // Streaming download verifies exact bytes
      int lastReceived = 0;
      final savedFile = await client.downloadFile(
        baseUrl: baseUrl,
        pin: server.pin,
        fileItem: files.first,
        saveDirectory: downloadDir,
        onProgress: (received, total) => lastReceived = received,
      );

      expect(await savedFile.exists(), isTrue);
      expect(await savedFile.readAsString(), payload);
      expect(lastReceived, await sourceFile.length());
      expect(server.sharedFiles.first.downloadCount, 1);
    } finally {
      client.dispose();
      await server.stop();
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    }
  });

  test('parseHotspotQr extracts address and PIN accurately', () {
    final full = parseHotspotQr('http://192.168.43.1:8080/?pin=4821');
    expect(full, isNotNull);
    expect(full!.address, '192.168.43.1:8080');
    expect(full.pin, '4821');

    final noScheme = parseHotspotQr('172.20.10.1:8080?pin=9900');
    expect(noScheme, isNotNull);
    expect(noScheme!.address, '172.20.10.1:8080');
    expect(noScheme.pin, '9900');

    expect(parseHotspotQr('   '), isNull);
  });

  test('HotspotDiscoveryBroadcaster and Listener discover devices over UDP', () async {
    final discoveredCompleter = Completer<List<DiscoveredDevice>>();
    final listener = HotspotDiscoveryListener(
      discoveryPort: 0,
      onDevicesChanged: (devices) {
        if (devices.isNotEmpty && !discoveredCompleter.isCompleted) {
          discoveredCompleter.complete(devices);
        }
      },
    );

    await listener.start();
    final broadcaster = HotspotDiscoveryBroadcaster(
      sessionId: 'sender-test-1',
      getDeviceName: () => 'Han Phone',
      getIp: () => '192.168.43.1',
      getServerPort: () => 8080,
      getFileCount: () => 3,
      discoveryPort: listener.boundPort,
      interval: const Duration(milliseconds: 200),
      overrideTargets: [InternetAddress.loopbackIPv4],
    );

    try {
      await broadcaster.start();
      final devices = await discoveredCompleter.future.timeout(
        const Duration(seconds: 3),
      );
      expect(devices, hasLength(1));
      expect(devices.first.name, 'Han Phone');
      expect(devices.first.address, '192.168.43.1:8080');
      expect(devices.first.fileCount, 3);
    } finally {
      broadcaster.stop();
      listener.stop();
    }
  });
}
