import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class FileUtils {
  static String joinPath(String dir, String name) {
    final cleanDir = normalizePath(dir);
    if (cleanDir == '/') return '/$name';
    return '$cleanDir/$name';
  }

  static String normalizePath(String rawPath) {
    var path = rawPath.trim().replaceAll('\\', '/');
    while (path.contains('//')) {
      path = path.replaceAll('//', '/');
    }
    if (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return path;
  }

  static String getFileName(String path) {
    final normalized = normalizePath(path);
    if (normalized == '/') return '/';
    final idx = normalized.lastIndexOf('/');
    return idx == -1 ? normalized : normalized.substring(idx + 1);
  }

  static bool isRestrictedAndroidPath(String rawPath) {
    final path = normalizePath(rawPath).toLowerCase();
    return path.contains('/android/data') || path.contains('/android/obb');
  }

  static IconData getFileIcon(String extension) {
    switch (extension.toLowerCase()) {
      // Images
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'gif':
      case 'bmp':
      case 'webp':
      case 'svg':
      case 'ico':
        return Icons.image;
      // Videos
      case 'mp4':
      case 'mkv':
      case 'avi':
      case 'mov':
      case 'wmv':
      case 'flv':
      case 'webm':
      case '3gp':
        return Icons.video_file;
      // Audio
      case 'mp3':
      case 'wav':
      case 'flac':
      case 'aac':
      case 'ogg':
      case 'wma':
      case 'm4a':
        return Icons.audio_file;
      // Documents
      case 'pdf':
        return Icons.picture_as_pdf;
      case 'doc':
      case 'docx':
        return Icons.description;
      case 'xls':
      case 'xlsx':
      case 'csv':
        return Icons.table_chart;
      case 'ppt':
      case 'pptx':
        return Icons.slideshow;
      case 'txt':
      case 'log':
      case 'md':
        return Icons.text_snippet;
      // Code
      case 'dart':
      case 'java':
      case 'kt':
      case 'py':
      case 'js':
      case 'ts':
      case 'html':
      case 'css':
      case 'xml':
      case 'json':
      case 'yaml':
      case 'yml':
      case 'c':
      case 'cpp':
      case 'h':
      case 'swift':
      case 'rb':
      case 'go':
      case 'rs':
      case 'sh':
        return Icons.code;
      // Archives
      case 'zip':
      case 'rar':
      case '7z':
      case 'tar':
      case 'gz':
      case 'bz2':
      case 'xz':
        return Icons.folder_zip;
      // APK
      case 'apk':
      case 'aab':
        return Icons.android;
      // Fonts
      case 'ttf':
      case 'otf':
      case 'woff':
      case 'woff2':
        return Icons.font_download;
      // Database
      case 'db':
      case 'sqlite':
      case 'sql':
        return Icons.storage;
      default:
        return Icons.insert_drive_file;
    }
  }

  static String formatDiskSize(int bytes) {
    if (bytes <= 0) return '0G';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}M';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)}G';
  }

  static String formatCompactDate(DateTime date) {
    if (date.year <= 1970) return '--';
    return DateFormat('yy-MM-dd HH:mm').format(date);
  }

  static bool isZipFile(String extension) {
    return extension.toLowerCase() == 'zip';
  }

  static bool isApkFile(String extension) {
    return extension.toLowerCase() == 'apk';
  }

  static bool isEditableTextFile(String extension) {
    const exts = {
      'txt',
      'log',
      'md',
      'json',
      'xml',
      'yaml',
      'yml',
      'ini',
      'cfg',
      'conf',
      'properties',
      'lua',
      'sh',
      'bat',
      'py',
      'dart',
      'js',
      'ts',
      'html',
      'css',
      'csv',
      'sql',
      'java',
      'kt',
      'c',
      'cpp',
      'h',
      'gradle',
      'pro',
      'env',
      'toml',
    };
    return exts.contains(extension.toLowerCase());
  }

  static String formatFileSize(int bytes) {
    if (bytes < 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  static String formatDate(DateTime date) {
    final now = DateTime.now();
    final diff = now.difference(date);

    if (diff.inDays == 0) {
      return 'Today ${DateFormat.Hm().format(date)}';
    } else if (diff.inDays == 1) {
      return 'Yesterday ${DateFormat.Hm().format(date)}';
    } else if (diff.inDays < 7) {
      return DateFormat('EEE, HH:mm').format(date);
    } else if (date.year == now.year) {
      return DateFormat('MMM d, HH:mm').format(date);
    }
    return DateFormat('MMM d, yyyy').format(date);
  }

  static String getFileExtension(String path) {
    final name = path.split(Platform.pathSeparator).last;
    final dotIndex = name.lastIndexOf('.');
    if (dotIndex == -1 || dotIndex == name.length - 1) return '';
    return name.substring(dotIndex + 1);
  }

  static String getMimeType(String extension) {
    switch (extension.toLowerCase()) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'gif':
        return 'image/gif';
      case 'webp':
        return 'image/webp';
      case 'svg':
        return 'image/svg+xml';
      case 'bmp':
        return 'image/bmp';
      case 'mp4':
        return 'video/mp4';
      case 'mkv':
        return 'video/x-matroska';
      case 'avi':
        return 'video/x-msvideo';
      case 'mov':
        return 'video/quicktime';
      case 'webm':
        return 'video/webm';
      case '3gp':
        return 'video/3gpp';
      case 'mp3':
        return 'audio/mpeg';
      case 'wav':
        return 'audio/wav';
      case 'flac':
        return 'audio/flac';
      case 'aac':
        return 'audio/aac';
      case 'ogg':
        return 'audio/ogg';
      case 'm4a':
        return 'audio/mp4';
      case 'pdf':
        return 'application/pdf';
      case 'doc':
        return 'application/msword';
      case 'docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case 'xls':
        return 'application/vnd.ms-excel';
      case 'xlsx':
        return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
      case 'ppt':
        return 'application/vnd.ms-powerpoint';
      case 'pptx':
        return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
      case 'txt':
      case 'log':
      case 'md':
        return 'text/plain';
      case 'html':
        return 'text/html';
      case 'css':
        return 'text/css';
      case 'json':
        return 'application/json';
      case 'xml':
        return 'application/xml';
      case 'zip':
        return 'application/zip';
      case 'rar':
        return 'application/x-rar-compressed';
      case '7z':
        return 'application/x-7z-compressed';
      case 'tar':
        return 'application/x-tar';
      case 'gz':
        return 'application/gzip';
      case 'apk':
        return 'application/vnd.android.package-archive';
      case 'csv':
        return 'text/csv';
      default:
        return 'application/octet-stream';
    }
  }

  static bool isImageFile(String extension) {
    return [
      'jpg',
      'jpeg',
      'png',
      'gif',
      'bmp',
      'webp',
      'svg',
      'ico',
    ].contains(extension.toLowerCase());
  }

  static bool isVideoFile(String extension) {
    return [
      'mp4',
      'mkv',
      'avi',
      'mov',
      'wmv',
      'flv',
      'webm',
      '3gp',
    ].contains(extension.toLowerCase());
  }

  static bool isAudioFile(String extension) {
    return [
      'mp3',
      'wav',
      'flac',
      'aac',
      'ogg',
      'wma',
      'm4a',
    ].contains(extension.toLowerCase());
  }

  static bool isDocumentFile(String extension) {
    return [
      'pdf',
      'doc',
      'docx',
      'xls',
      'xlsx',
      'ppt',
      'pptx',
      'txt',
      'log',
      'md',
      'csv',
    ].contains(extension.toLowerCase());
  }

  static List<String> getStoragePaths() {
    final paths = <String>[];
    // Internal storage
    const internalPath = '/storage/emulated/0';
    if (Directory(internalPath).existsSync()) {
      paths.add(internalPath);
    }

    // Check common SD card mount points
    const sdPaths = [
      '/storage/sdcard1',
      '/storage/extSdCard',
      '/mnt/extSdCard',
    ];
    for (final sdPath in sdPaths) {
      if (Directory(sdPath).existsSync()) {
        paths.add(sdPath);
      }
    }

    // Also check /storage for other mounted volumes
    try {
      final storageDir = Directory('/storage');
      if (storageDir.existsSync()) {
        for (final entity in storageDir.listSync()) {
          if (entity is Directory) {
            final name = entity.path.split('/').last;
            if (name != 'emulated' &&
                name != 'self' &&
                !paths.contains(entity.path)) {
              paths.add(entity.path);
            }
          }
        }
      }
    } catch (_) {}

    if (paths.isEmpty) {
      paths.add('/storage/emulated/0');
    }

    return paths;
  }

  static List<MapEntry<String, String>> getQuickDestinationPaths(
    String homePath,
  ) {
    final suggestions = <MapEntry<String, String>>[
      MapEntry('Internal Storage', homePath),
    ];

    const subFolders = [
      'Download',
      'Documents',
      'Pictures',
      'DCIM',
      'Music',
      'Android/data',
      'Android/obb',
    ];
    for (final folder in subFolders) {
      final fullPath = joinPath(homePath, folder);
      if (Directory(fullPath).existsSync()) {
        suggestions.add(MapEntry(folder, fullPath));
      }
    }

    for (final storagePath in getStoragePaths()) {
      if (storagePath != homePath) {
        final label = 'SD (${getFileName(storagePath)})';
        suggestions.add(MapEntry(label, storagePath));
      }
    }

    return suggestions;
  }

  static Color getFileColor(String extension) {
    if (isImageFile(extension)) return Colors.pink;
    if (isVideoFile(extension)) return Colors.red;
    if (isAudioFile(extension)) return Colors.purple;
    if (isDocumentFile(extension)) return Colors.blue;
    switch (extension.toLowerCase()) {
      case 'apk':
        return Colors.green;
      case 'zip':
      case 'rar':
      case '7z':
      case 'tar':
      case 'gz':
        return Colors.orange;
      case 'dart':
      case 'java':
      case 'py':
      case 'js':
      case 'ts':
      case 'html':
      case 'css':
      case 'json':
        return Colors.teal;
      default:
        return Colors.grey;
    }
  }
}
