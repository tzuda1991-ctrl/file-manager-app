import '../utils/file_utils.dart';

enum AccessSource { local, shizuku, saf }

class FileEntry {
  final String path;
  final String name;
  final bool isDirectory;
  final int size;
  final DateTime modified;
  final int? itemCount;
  final AccessSource source;
  final String? modeString;

  const FileEntry({
    required this.path,
    required this.name,
    required this.isDirectory,
    required this.size,
    required this.modified,
    this.itemCount,
    this.source = AccessSource.local,
    this.modeString,
  });

  String get parentPath {
    final idx = path.lastIndexOf('/');
    if (idx <= 0) return '/';
    return path.substring(0, idx);
  }

  String get extension => isDirectory ? '' : FileUtils.getFileExtension(path);

  factory FileEntry.fromMap(Map<dynamic, dynamic> map) {
    final srcStr = map['source'] as String? ?? 'local';
    final source = switch (srcStr) {
      'shizuku' => AccessSource.shizuku,
      'saf' => AccessSource.saf,
      _ => AccessSource.local,
    };
    final rawCount = (map['itemCount'] as num?)?.toInt() ?? -1;
    final rawMod = (map['modified'] as num?)?.toInt() ?? 0;
    return FileEntry(
      path: map['path'] as String? ?? '',
      name: map['name'] as String? ?? '',
      isDirectory: map['isDirectory'] as bool? ?? false,
      size: (map['size'] as num?)?.toInt() ?? 0,
      modified: rawMod > 0
          ? DateTime.fromMillisecondsSinceEpoch(rawMod)
          : DateTime(1970),
      itemCount: rawCount >= 0 ? rawCount : null,
      source: source,
      modeString: map['permissions'] as String?,
    );
  }
}
