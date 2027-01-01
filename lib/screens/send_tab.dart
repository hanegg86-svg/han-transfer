import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models/shared_file_item.dart';
import '../services/hotspot_discovery.dart';
import '../services/hotspot_server.dart';
import '../services/network_utils.dart';

class SendTab extends StatefulWidget {
  const SendTab({super.key});

  @override
  State<SendTab> createState() => _SendTabState();
}

class _SendTabState extends State<SendTab> {
  HotspotServer? _server;
  HotspotDiscoveryBroadcaster? _broadcaster;
  late final TextEditingController _deviceNameController;
  final String _sessionId = 'dev_${DateTime.now().microsecondsSinceEpoch}';
  List<NetworkInterfaceCandidate> _ipCandidates = [];
  String? _selectedIp;
  String _statusMessage = 'เปิด Hotspot แล้วกด "เริ่มแชร์" เพื่อให้เครื่องอื่นค้นหาเจออัตโนมัติ';
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    final defaultName = Platform.localHostname.isNotEmpty
        ? Platform.localHostname
        : 'มือถือผู้ส่ง';
    _deviceNameController = TextEditingController(text: defaultName);
    _initServerAndNetwork();
  }

  Future<void> _initServerAndNetwork() async {
    final baseDir = await getApplicationDocumentsDirectory();
    final receiveDir = Directory(p.join(baseDir.path, 'HotspotShareReceived'));
    _server = HotspotServer(
      receiveDirectory: receiveDir,
      onTransferEvent: (msg) {
        if (!mounted) return;
        setState(() => _statusMessage = msg);
      },
    );
    _broadcaster = HotspotDiscoveryBroadcaster(
      sessionId: _sessionId,
      getDeviceName: () => _deviceNameController.text,
      getIp: () => _selectedIp,
      getServerPort: () => _server?.port ?? 0,
      getFileCount: () => _server?.sharedFiles.length ?? 0,
    );
    await _refreshIps();
  }

  Future<void> _refreshIps() async {
    final candidates = await NetworkUtils.getLocalIpCandidates();
    if (!mounted) return;
    setState(() {
      _ipCandidates = candidates;
      if (candidates.isNotEmpty) {
        if (_selectedIp == null || !candidates.any((c) => c.ip == _selectedIp)) {
          _selectedIp = candidates.first.ip;
        }
      } else {
        _selectedIp = null;
      }
    });
  }

  Future<void> _toggleServer() async {
    final server = _server;
    if (server == null) return;

    if (server.isRunning) {
      _broadcaster?.stop();
      await server.stop();
      await _setWakelock(false);
      if (!mounted) return;
      setState(() {
        _statusMessage = 'หยุดการแชร์แล้ว';
      });
      return;
    }

    setState(() => _starting = true);
    try {
      await _refreshIps();
      final port = await server.start(preferredPort: 8080);
      await _broadcaster?.start();
      await _setWakelock(true);
      if (!mounted) return;
      setState(() {
        _statusMessage = 'กำลังแชร์บนพอร์ต $port · ประกาศตัวในวง Hotspot แล้ว';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'ไม่สามารถเริ่มเซิร์ฟเวอร์ได้: $e';
      });
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _setWakelock(bool enable) async {
    try {
      if (enable) {
        await WakelockPlus.enable();
      } else {
        await WakelockPlus.disable();
      }
    } catch (_) {
      // Ignore on unsupported desktop/test platforms
    }
  }

  Future<void> _pickFiles() async {
    final server = _server;
    if (server == null) return;

    final pickedFiles = await FilePicker.pickFiles();
    if (pickedFiles.isEmpty) return;

    final items = <SharedFileItem>[];
    for (final f in pickedFiles) {
      final path = f.path;
      if (path == null) continue;
      final file = File(path);
      final size = await file.length();
      items.add(
        SharedFileItem(
          id: '${DateTime.now().microsecondsSinceEpoch}_${items.length}',
          name: f.name,
          path: path,
          size: size,
        ),
      );
    }

    server.addFiles(items);
    if (!mounted) return;
    setState(() {
      _statusMessage = 'เพิ่มไฟล์แล้ว ${items.length} ไฟล์';
    });
  }

  String? get _shareUrl {
    final server = _server;
    if (server == null || !server.isRunning || _selectedIp == null) return null;
    return 'http://$_selectedIp:${server.port}/?pin=${server.pin}';
  }

  @override
  void dispose() {
    _broadcaster?.stop();
    _deviceNameController.dispose();
    _setWakelock(false);
    _server?.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final server = _server;
    final isRunning = server?.isRunning ?? false;
    final files = server?.sharedFiles ?? const [];
    final shareUrl = _shareUrl;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Network & Server Control Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      isRunning ? Icons.wifi_tethering : Icons.wifi_tethering_off,
                      color: isRunning ? Colors.greenAccent : Colors.grey,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isRunning ? 'กำลังเปิดแชร์ในวง Hotspot' : 'พร้อมส่งไฟล์ผ่าน Hotspot',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'รีเฟรช IP',
                      onPressed: _refreshIps,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _statusMessage,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.grey[400],
                      ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _deviceNameController,
                  decoration: const InputDecoration(
                    labelText: 'ชื่อเครื่องที่จะแสดงให้เครื่องอื่นเห็น',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: Icon(Icons.smartphone, size: 18),
                  ),
                ),
                const SizedBox(height: 10),
                if (_ipCandidates.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: _selectedIp,
                    decoration: const InputDecoration(
                      labelText: 'IP ของเครื่องนี้ในวง Hotspot / Wi-Fi',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: _ipCandidates
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.ip,
                            child: Text('${c.ip} (${c.interfaceName})'),
                          ),
                        )
                        .toList(),
                    onChanged: (val) => setState(() => _selectedIp = val),
                  )
                else
                  const Text(
                    'ยังไม่พบ IP ในวง Wi-Fi/Hotspot — กรุณาเปิด Personal Hotspot หรือเชื่อม Wi-Fi แล้วกดรีเฟรช',
                    style: TextStyle(color: Colors.amber),
                  ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _starting ? null : _toggleServer,
                        icon: Icon(isRunning ? Icons.stop : Icons.play_arrow),
                        label: Text(isRunning ? 'หยุดแชร์' : 'เริ่มแชร์ไฟล์'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: _pickFiles,
                      icon: const Icon(Icons.add_circle_outline),
                      label: const Text('เลือกไฟล์'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 14),

        // QR Code & PIN Card when running
        if (isRunning && shareUrl != null && server != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Text(
                    'ให้เครื่องรับสแกน QR Code (หรือเปิดผ่านเบราว์เซอร์)',
                    style: Theme.of(context).textTheme.titleSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: QrImageView(
                      data: shareUrl,
                      version: QrVersions.auto,
                      size: 190,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SelectableText(
                    'http://$_selectedIp:${server.port}',
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Chip(
                        avatar: const Icon(Icons.lock, size: 16),
                        label: Text(
                          'PIN: ${server.pin}',
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'คัดลอกลิงก์',
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: shareUrl));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('คัดลอกลิงก์พร้อม PIN แล้ว')),
                          );
                        },
                        icon: const Icon(Icons.copy, size: 20),
                      ),
                      IconButton(
                        tooltip: 'สุ่ม PIN ใหม่',
                        onPressed: () {
                          server.regeneratePin();
                          setState(() {});
                        },
                        icon: const Icon(Icons.casino, size: 20),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

        const SizedBox(height: 14),

        // Selected Files List
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'ไฟล์ที่เลือกไว้ (${files.length})',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (files.isNotEmpty)
              TextButton(
                onPressed: () {
                  server?.clearFiles();
                  setState(() {});
                },
                child: const Text('ล้างทั้งหมด'),
              ),
          ],
        ),
        if (files.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(Icons.folder_open, size: 42, color: Colors.grey[500]),
                  const SizedBox(height: 8),
                  const Text('ยังไม่ได้เลือกไฟล์ที่จะส่ง'),
                  const SizedBox(height: 4),
                  Text(
                    'กดปุ่ม "เลือกไฟล์" ด้านบนเพื่อเพิ่มรูป วิดีโอ หรือเอกสาร',
                    style: TextStyle(color: Colors.grey[500], fontSize: 12),
                  ),
                ],
              ),
            ),
          )
        else
          ...files.map(
            (item) => Card(
              child: ListTile(
                leading: const Icon(Icons.insert_drive_file_outlined),
                title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  '${formatBytes(item.size)} · ดาวน์โหลดแล้ว ${item.downloadCount} ครั้ง',
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    server?.removeFile(item.id);
                    setState(() {});
                  },
                ),
              ),
            ),
          ),
      ],
    );
  }
}
