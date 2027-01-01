class SharedFileItem {
  SharedFileItem({
    required this.id,
    required this.name,
    required this.path,
    required this.size,
    this.downloadCount = 0,
  });

  final String id;
  final String name;
  final String path;
  final int size;
  int downloadCount;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'size': size,
      };
}

class RemoteFileItem {
  const RemoteFileItem({
    required this.id,
    required this.name,
    required this.size,
  });

  final String id;
  final String name;
  final int size;

  factory RemoteFileItem.fromJson(Map<String, dynamic> json) {
    return RemoteFileItem(
      id: json['id'] as String,
      name: json['name'] as String,
      size: (json['size'] as num).toInt(),
    );
  }
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}
