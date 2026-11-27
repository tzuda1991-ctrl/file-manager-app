import 'dart:io';

import 'package:flutter/services.dart';

import '../models/file_entry.dart';

class ShizukuStatus {
  final bool installed;
  final bool running;
  final bool permitted;
  final bool connected;
  final int uid;

  const ShizukuStatus({
    this.installed = false,
    this.running = false,
    this.permitted = false,
    this.connected = false,
    this.uid = -1,
  });

  factory ShizukuStatus.fromMap(Map<dynamic, dynamic>? map) {
    if (map == null) return const ShizukuStatus();
    return ShizukuStatus(
      installed: map['installed'] as bool? ?? false,
      running: map['running'] as bool? ?? false,
      permitted: map['permitted'] as bool? ?? false,
      connected: map['connected'] as bool? ?? false,
      uid: (map['uid'] as num?)?.toInt() ?? -1,
    );
  }
}

class DiskSpaceInfo {
  final int totalBytes;
  final int freeBytes;
  final int usedBytes;

  const DiskSpaceInfo({
    this.totalBytes = 0,
    this.freeBytes = 0,
    this.usedBytes = 0,
  });

  factory DiskSpaceInfo.fromMap(Map<dynamic, dynamic>? map) {
    if (map == null) return const DiskSpaceInfo();
    return DiskSpaceInfo(
      totalBytes: (map['totalBytes'] as num?)?.toInt() ?? 0,
      freeBytes: (map['freeBytes'] as num?)?.toInt() ?? 0,
      usedBytes: (map['usedBytes'] as num?)?.toInt() ?? 0,
    );
  }
}

class FileHashResult {
  final bool ok;
  final String? md5;
  final String? sha1;
  final String? sha256;
  final String? crc32;
  final String? error;

  const FileHashResult({
    required this.ok,
    this.md5,
    this.sha1,
    this.sha256,
    this.crc32,
    this.error,
  });
}

class ApkInfoResult {
  final bool ok;
  final String? appName;
  final String? packageName;
  final String? versionName;
  final int? versionCode;
  final int? minSdk;
  final int? targetSdk;
  final String? error;

  const ApkInfoResult({
    required this.ok,
    this.appName,
    this.packageName,
    this.versionName,
    this.versionCode,
    this.minSdk,
    this.targetSdk,
    this.error,
  });
}

class OperationResult {
  final bool ok;
  final String? error;

  const OperationResult({required this.ok, this.error});
}

class ZipEntryInfo {
  final String name;
  final bool isDirectory;
  final int size;
  final int compressedSize;
  final DateTime modified;

  const ZipEntryInfo({
    required this.name,
    required this.isDirectory,
    required this.size,
    required this.compressedSize,
    required this.modified,
  });
}

class ZipListResult {
  final bool ok;
  final List<ZipEntryInfo> entries;
  final String? error;

  const ZipListResult({required this.ok, this.entries = const [], this.error});
}

class FolderStatsResult {
  final bool ok;
  final int totalBytes;
  final int fileCount;
  final int folderCount;
  final String? error;

  const FolderStatsResult({
    required this.ok,
    this.totalBytes = 0,
    this.fileCount = 0,
    this.folderCount = 0,
    this.error,
  });
}

class HexChunkResult {
  final bool ok;
  final int totalSize;
  final int offset;
  final String bytesHex;
  final String? error;

  const HexChunkResult({
    required this.ok,
    this.totalSize = 0,
    this.offset = 0,
    this.bytesHex = '',
    this.error,
  });
}

class PrivilegedListResult {
  final bool ok;
  final AccessSource source;
  final List<FileEntry> items;
  final String? error;

  const PrivilegedListResult({
    required this.ok,
    required this.source,
    this.items = const [],
    this.error,
  });
}

class PrivilegedFsService {
  static const MethodChannel _channel = MethodChannel(
    'com.filemanager.app/privileged_fs',
  );

  static bool get _isAndroid => Platform.isAndroid;

  static Future<ShizukuStatus> getShizukuStatus() async {
    if (!_isAndroid) return const ShizukuStatus();
    try {
      final res = await _channel.invokeMapMethod<dynamic, dynamic>(
        'getShizukuStatus',
      );
      return ShizukuStatus.fromMap(res);
    } catch (_) {
      return const ShizukuStatus();
    }
  }

  static Future<ShizukuStatus> connectShizuku() async {
    if (!_isAndroid) return const ShizukuStatus();
    try {
      final res = await _channel.invokeMapMethod<dynamic, dynamic>(
        'connectShizuku',
      );
      return ShizukuStatus.fromMap(res);
    } catch (_) {
      return const ShizukuStatus();
    }
  }

  static Future<bool> openShizukuApp() async {
    if (!_isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openShizukuApp') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openWirelessDebugging() async {
    if (!_isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openWirelessDebugging') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestSafTree(String? targetPath) async {
    if (!_isAndroid) return false;
    try {
      final res = await _channel.invokeMapMethod<dynamic, dynamic>(
        'requestSafTree',
        {'path': targetPath},
      );
      return res?['granted'] as bool? ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> hasSafAccess(String path) async {
    if (!_isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('hasSafAccess', {
            'path': path,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<PrivilegedListResult> listDir(
    String path, {
    bool showHidden = false,
  }) async {
    if (!_isAndroid) {
      return const PrivilegedListResult(
        ok: false,
        source: AccessSource.local,
        error: 'Not supported on this platform',
      );
    }
    try {
      final res = await _channel.invokeMapMethod<dynamic, dynamic>('listDir', {
        'path': path,
        'showHidden': showHidden,
      });
      if (res == null) {
        return const PrivilegedListResult(
          ok: false,
          source: AccessSource.local,
          error: 'No response from privileged service',
        );
      }
      final ok = res['ok'] as bool? ?? false;
      final srcStr = res['source'] as String? ?? 'none';
      final source = switch (srcStr) {
        'shizuku' => AccessSource.shizuku,
        'saf' => AccessSource.saf,
        _ => AccessSource.local,
      };
      if (!ok) {
        return PrivilegedListResult(
          ok: false,
          source: source,
          error: res['error'] as String? ?? 'Permission denied',
        );
      }
      final rawItems = res['items'] as List<dynamic>? ?? const [];
      final items = rawItems
          .whereType<Map<dynamic, dynamic>>()
          .map(FileEntry.fromMap)
          .toList();
      return PrivilegedListResult(ok: true, source: source, items: items);
    } catch (e) {
      return PrivilegedListResult(
        ok: false,
        source: AccessSource.local,
        error: e.toString(),
      );
    }
  }

  static Future<FileEntry?> statPath(String path) async {
    if (!_isAndroid) return null;
    try {
      final res = await _channel.invokeMapMethod<dynamic, dynamic>('statPath', {
        'path': path,
      });
      if (res == null || res['exists'] != true) return null;
      return FileEntry.fromMap(res);
    } catch (_) {
      return null;
    }
  }

  static Future<bool> exists(String path) async {
    if (!_isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('exists', {'path': path}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isDirectory(String path) async {
    if (!_isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('isDirectory', {'path': path}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> mkdirs(String path) async {
    if (!_isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('mkdirs', {'path': path}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> deletePath(String path) async {
    if (!_isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('deletePath', {'path': path}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> renamePath(String oldPath, String newName) async {
    if (!_isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('renamePath', {
            'oldPath': oldPath,
            'newName': newName,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> copyPath(String srcPath, String destPath) async {
    if (!_isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('copyPath', {
            'srcPath': srcPath,
            'destPath': destPath,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> movePath(String srcPath, String destPath) async {
    if (!_isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('movePath', {
            'srcPath': srcPath,
            'destPath': destPath,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<List<FileEntry>> searchFiles(
    String basePath,
    String query, {
    bool recursive = false,
    int limit = 300,
  }) async {
    if (!_isAndroid) return [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('searchFiles', {
        'basePath': basePath,
        'query': query,
        'recursive': recursive,
        'limit': limit,
      });
      if (raw == null) return [];
      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map(FileEntry.fromMap)
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<String?> prepareTempCopy(String srcPath) async {
    if (!_isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('prepareTempCopy', {
        'srcPath': srcPath,
      });
    } catch (_) {
      return null;
    }
  }

  static Future<DiskSpaceInfo> getDiskSpace(String path) async {
    if (!_isAndroid) return const DiskSpaceInfo();
    try {
      final res = await _channel.invokeMapMethod<dynamic, dynamic>(
        'getDiskSpace',
        {'path': path},
      );
      return DiskSpaceInfo.fromMap(res);
    } catch (_) {
      return const DiskSpaceInfo();
    }
  }

  static Future<OperationResult> zipPaths(
    List<String> srcPaths,
    String destZipPath,
  ) async {
    if (!_isAndroid) {
      return const OperationResult(ok: false, error: 'Unsupported platform');
    }
    try {
      final res = await _channel.invokeMapMethod<dynamic, dynamic>('zipPaths', {
        'srcPaths': srcPaths,
        'destZipPath': destZipPath,
      });
      return OperationResult(
        ok: res?['ok'] as bool? ?? false,
        error: res?['error'] as String?,
      );
    } catch (e) {
      return OperationResult(ok: false, error: e.toString());
    }
  }

  static Future<OperationResult> unzipFile(
    String zipPath,
    String destDirPath,
  ) async {
    if (!_isAndroid) {
      return const OperationResult(ok: false, error: 'Unsupported platform');
    }
    try {
      final res = await _channel.invokeMapMethod<dynamic, dynamic>(
        'unzipFile',
        {'zipPath': zipPath, 'destDirPath': destDirPath},
      );
      return OperationResult(
        ok: res?['ok'] as bool? ?? false,
        error: res?['error'] as String?,
      );
    } catch (e) {
      return OperationResult(ok: false, error: e.toString());
    }
  }

  static Future<FileHashResult> computeFileHashes(String path) async {
    if (!_isAndroid) {
      return const FileHashResult(ok: false, error: 'Unsupported platform');
    }
    try {
      final res = await _channel.invokeMapMethod<dynamic, dynamic>(
        'computeFileHashes',
        {'path': path},
      );
      if (res == null || res['ok'] != true) {
        return FileHashResult(
          ok: false,
          error: res?['error'] as String? ?? 'Failed to calculate hashes',
        );
      }
      return FileHashResult(
        ok: true,
        md5: res['md5'] as String?,
        sha1: res['sha1'] as String?,
        sha256: res['sha256'] as String?,
        crc32: res['crc32'] as String?,
      );
    } catch (e) {
      return FileHashResult(ok: false, error: e.toString());
    }
  }

  static Future<ApkInfoResult> getApkInfo(String path) async {
    if (!_isAndroid) {
      return const ApkInfoResult(ok: false, error: 'Unsupported platform');
    }
    try {
      final res = await _channel.invokeMapMethod<dynamic, dynamic>(
        'getApkInfo',
        {'path': path},
      );
      if (res == null || res['ok'] != true) {
        return ApkInfoResult(
          ok: false,
          error: res?['error'] as String? ?? 'Could not parse APK',
        );
      }
      return ApkInfoResult(
        ok: true,
        appName: res['appName'] as String?,
        packageName: res['packageName'] as String?,
        versionName: res['versionName'] as String?,
        versionCode: (res['versionCode'] as num?)?.toInt(),
        minSdk: (res['minSdk'] as num?)?.toInt(),
        targetSdk: (res['targetSdk'] as num?)?.toInt(),
      );
    } catch (e) {
      return ApkInfoResult(ok: false, error: e.toString());
    }
  }

  static Future<ZipListResult> listZipEntries(String zipPath) async {
    if (!_isAndroid) {
      return const ZipListResult(ok: false, error: 'Unsupported platform');
    }
    try {
      final res = await _channel.invokeMapMethod<dynamic, dynamic>(
        'listZipEntries',
        {'zipPath': zipPath},
      );
      if (res == null || res['ok'] != true) {
        return ZipListResult(
          ok: false,
          error: res?['error'] as String? ?? 'Could not list ZIP entries',
        );
      }
      final raw = res['entries'] as List<dynamic>? ?? const [];
      final entries = raw.whereType<Map<dynamic, dynamic>>().map((m) {
        final t = (m['time'] as num?)?.toInt() ?? 0;
        return ZipEntryInfo(
          name: m['name'] as String? ?? '',
          isDirectory: m['isDirectory'] as bool? ?? false,
          size: (m['size'] as num?)?.toInt() ?? 0,
          compressedSize: (m['compressedSize'] as num?)?.toInt() ?? 0,
          modified: t > 0
              ? DateTime.fromMillisecondsSinceEpoch(t)
              : DateTime(1970),
        );
      }).toList();
      return ZipListResult(ok: true, entries: entries);
    } catch (e) {
      return ZipListResult(ok: false, error: e.toString());
    }
  }

  static Future<OperationResult> extractZipEntries(
    String zipPath,
    List<String> entryNames,
    String destDirPath,
  ) async {
    if (!_isAndroid) {
      return const OperationResult(ok: false, error: 'Unsupported platform');
    }
    try {
      final res = await _channel.invokeMapMethod<dynamic, dynamic>(
        'extractZipEntries',
        {
          'zipPath': zipPath,
          'entryNames': entryNames,
          'destDirPath': destDirPath,
        },
      );
      return OperationResult(
        ok: res?['ok'] as bool? ?? false,
        error: res?['error'] as String?,
      );
    } catch (e) {
      return OperationResult(ok: false, error: e.toString());
    }
  }

  static Future<FolderStatsResult> computeFolderStats(String path) async {
    if (!_isAndroid) {
      return const FolderStatsResult(ok: false, error: 'Unsupported platform');
    }
    try {
      final res = await _channel.invokeMapMethod<dynamic, dynamic>(
        'computeFolderStats',
        {'path': path},
      );
      if (res == null || res['ok'] != true) {
        return FolderStatsResult(
          ok: false,
          error: res?['error'] as String? ?? 'Could not calculate folder size',
        );
      }
      return FolderStatsResult(
        ok: true,
        totalBytes: (res['totalBytes'] as num?)?.toInt() ?? 0,
        fileCount: (res['fileCount'] as num?)?.toInt() ?? 0,
        folderCount: (res['folderCount'] as num?)?.toInt() ?? 0,
      );
    } catch (e) {
      return FolderStatsResult(ok: false, error: e.toString());
    }
  }

  static Future<HexChunkResult> readHexChunk(
    String path, {
    int offset = 0,
    int length = 4096,
  }) async {
    if (!_isAndroid) {
      return const HexChunkResult(ok: false, error: 'Unsupported platform');
    }
    try {
      final res = await _channel.invokeMapMethod<dynamic, dynamic>(
        'readHexChunk',
        {'path': path, 'offset': offset, 'length': length},
      );
      if (res == null || res['ok'] != true) {
        return HexChunkResult(
          ok: false,
          error: res?['error'] as String? ?? 'Could not read hex chunk',
        );
      }
      return HexChunkResult(
        ok: true,
        totalSize: (res['totalSize'] as num?)?.toInt() ?? 0,
        offset: (res['offset'] as num?)?.toInt() ?? 0,
        bytesHex: res['bytesHex'] as String? ?? '',
      );
    } catch (e) {
      return HexChunkResult(ok: false, error: e.toString());
    }
  }
}
