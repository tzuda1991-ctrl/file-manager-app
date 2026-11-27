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
}
