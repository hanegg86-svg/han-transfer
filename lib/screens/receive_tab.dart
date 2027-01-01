import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/shared_file_item.dart';
import '../services/hotspot_client.dart';
import '../services/hotspot_discovery.dart';
import '../utils/qr_link_parser.dart';
import 'qr_scanner_screen.dart';

class ReceiveTab extends StatefulWidget {
  const ReceiveTab({super.key});

  @override
  State<ReceiveTab> createState() => _ReceiveTabState();
}

class _ReceiveTabState extends State<ReceiveTab> {
  final _urlController = TextEditingController(text: '192.168.43.1:8080');
  final _pinController = TextEditingController();
  final _pinFocusNode = FocusNode();
  final _client = HotspotClient();
  HotspotDiscoveryListener? _listener;

  bool _connecting = false;
  bool _scanningLan = false;
  String? _error;
  List<DiscoveredDevice> _discoveredDevices = [];
  List<RemoteFileItem> _remoteFiles = [];
  final Map<String, double> _progressById = {};
  final Map<String, String> _savedPathById = {};

  @override
  void initState() {
    super.initState();
    _startDiscovery();
  }

  Future<void> _startDiscovery() async {
    _listener?.stop();
    final listener = HotspotDiscoveryListener(
      onDevicesChanged: (devices) {
        if (!mounted) return;
        setState(() => _discoveredDevices = devices);
      },
    );
    _listener = listener;
    try {
      await listener.start();
      if (mounted) setState(() => _scanningLan = true);
    } catch (_) {
      if (mounted) setState(() => _scanningLan = false);
    }
  }

  void _selectDiscoveredDevice(DiscoveredDevice device) {
    setState(() {
      _urlController.text = device.address;
      _error = null;
    });
    _pinFocusNode.requestFocus();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('เลือกเครื่อง "${device.name}" แล้ว — กรอก PIN 4 หลักแล้วกดเชื่อมต่อ'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _scanQr() async {
    final result = await Navigator.of(context).push<ScannedShareTarget>(
      MaterialPageRoute(builder: (_) => const QrScannerScreen()),
    );
    if (result == null || !mounted) return;
    setState(() {
      _urlController.text = result.address;
      if (result.pin.isNotEmpty) {
        _pinController.text = result.pin;
      }
      _error = null;
    });
    if (result.pin.isNotEmpty) {
      await _connect();
    }
  }

  Future<void> _connect() async {
    setState(() {
      _connecting = true;
      _error = null;
    });

    try {
      final files = await _client.fetchFiles(
        baseUrl: _urlController.text,
        pin: _pinController.text,
      );
      if (!mounted) return;
      setState(() {
        _remoteFiles = files;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _download(RemoteFileItem item) async {
    setState(() {
      _progressById[item.id] = 0.0;
      _error = null;
    });

    try {
      final baseDir = await getApplicationDocumentsDirectory();
      final saveDir = Directory(p.join(baseDir.path, 'HotspotShareDownloads'));
      final saved = await _client.downloadFile(
        baseUrl: _urlController.text,
        pin: _pinController.text,
        fileItem: item,
        saveDirectory: saveDir,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _progressById[item.id] = total > 0 ? received / total : 0.0;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _progressById[item.id] = 1.0;
        _savedPathById[item.id] = saved.path;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('บันทึกไฟล์แล้ว: ${p.basename(saved.path)}')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _progressById.remove(item.id);
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  void dispose() {
    _listener?.stop();
    _pinFocusNode.dispose();
    _urlController.dispose();
    _pinController.dispose();
    _client.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Live Auto-Discovery Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.radar,
                      color: _scanningLan ? Colors.lightBlueAccent : Colors.grey,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'เครื่องที่พบในวง Hotspot (${_discoveredDevices.length})',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'ค้นหาใหม่',
                      onPressed: () {
                        _listener?.clear();
                        _startDiscovery();
                      },
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (_discoveredDevices.isEmpty)
                  Text(
                    _scanningLan
                        ? 'กำลังค้นหาเครื่องที่เปิดแชร์ในวง Hotspot อัตโนมัติ...'
                        : 'ไม่สามารถเปิดระบบค้นหาอัตโนมัติได้ — สามารถสแกน QR หรือกรอก IP ด้านล่างแทน',
                    style: TextStyle(color: Colors.grey[400], fontSize: 12),
                  )
                else
                  ..._discoveredDevices.map(
                    (dev) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const CircleAvatar(
                        child: Icon(Icons.smartphone, size: 20),
                      ),
                      title: Text(
                        dev.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text('${dev.address} · ${dev.fileCount} ไฟล์'),
                      trailing: FilledButton.tonal(
                        onPressed: () => _selectDiscoveredDevice(dev),
                        child: const Text('เลือก'),
                      ),
                      onTap: () => _selectDiscoveredDevice(dev),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'เชื่อมต่อเครื่องผู้ส่งในวง Hotspot',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 6),
                Text(
                  'แตะเลือกเครื่องที่พบด้านบน, สแกน QR, หรือกรอก IP และ PIN 4 หลัก',
                  style: TextStyle(color: Colors.grey[400], fontSize: 12),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: _connecting ? null : _scanQr,
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('สแกน QR Code เพื่อเชื่อมต่ออัตโนมัติ'),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    ActionChip(
                      label: const Text('Android Hotspot (192.168.43.1)'),
                      onPressed: () => _urlController.text = '192.168.43.1:8080',
                    ),
                    ActionChip(
                      label: const Text('iOS Hotspot (172.20.10.1)'),
                      onPressed: () => _urlController.text = '172.20.10.1:8080',
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _urlController,
                  decoration: const InputDecoration(
                    labelText: 'ที่อยู่ IP:Port ของผู้ส่ง',
                    hintText: '192.168.43.1:8080',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _pinController,
                  focusNode: _pinFocusNode,
                  keyboardType: TextInputType.number,
                  maxLength: 4,
                  decoration: const InputDecoration(
                    labelText: 'รหัส PIN 4 หลัก',
                    border: OutlineInputBorder(),
                    isDense: true,
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _connecting ? null : _connect,
                    icon: _connecting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.link),
                    label: Text(_connecting ? 'กำลังเชื่อมต่อ...' : 'ดึงรายการไฟล์'),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!, style: const TextStyle(color: Colors.redAccent)),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'ไฟล์จากเครื่องผู้ส่ง (${_remoteFiles.length})',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (_remoteFiles.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'ยังไม่มีรายการไฟล์ — กด "ดึงรายการไฟล์" หลังเชื่อมต่อ Hotspot',
                  style: TextStyle(color: Colors.grey[500]),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          )
        else
          ..._remoteFiles.map((item) {
            final progress = _progressById[item.id];
            final savedPath = _savedPathById[item.id];
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.file_download_outlined),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              Text(
                                formatBytes(item.size),
                                style: TextStyle(
                                  color: Colors.grey[400],
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        FilledButton.tonal(
                          onPressed: progress != null && progress < 1.0
                              ? null
                              : () => _download(item),
                          child: Text(savedPath != null ? 'โหลดอีกครั้ง' : 'รับไฟล์'),
                        ),
                      ],
                    ),
                    if (progress != null) ...[
                      const SizedBox(height: 8),
                      LinearProgressIndicator(value: progress),
                    ],
                    if (savedPath != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        'บันทึกไว้ที่: $savedPath',
                        style: const TextStyle(
                          color: Colors.greenAccent,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}
