import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

class PermissionHelper {
  static Future<bool> requestStoragePermission(BuildContext context) async {
    if (!Platform.isAndroid) return true;

    final deviceInfo = DeviceInfoPlugin();
    final androidInfo = await deviceInfo.androidInfo;
    final sdkInt = androidInfo.version.sdkInt;

    if (sdkInt >= 30) {
      // Android 11+ (API 30+): Use MANAGE_EXTERNAL_STORAGE
      final status = await Permission.manageExternalStorage.status;
      if (status.isGranted) return true;

      if (status.isPermanentlyDenied) {
        if (context.mounted) {
          return await _showSettingsDialog(context);
        }
        return false;
      }

      final result = await Permission.manageExternalStorage.request();
      if (result.isGranted) return true;

      if (result.isPermanentlyDenied && context.mounted) {
        return await _showSettingsDialog(context);
      }
      return false;
    } else {
      // Android 9-10 (API 28-29): Use READ/WRITE_EXTERNAL_STORAGE
      final readStatus = await Permission.storage.status;
      if (readStatus.isGranted) return true;

      if (readStatus.isPermanentlyDenied) {
        if (context.mounted) {
          return await _showSettingsDialog(context);
        }
        return false;
      }

      final result = await Permission.storage.request();
      if (result.isGranted) return true;

      if (result.isPermanentlyDenied && context.mounted) {
        return await _showSettingsDialog(context);
      }
      return false;
    }
  }

  static Future<bool> hasStoragePermission() async {
    if (!Platform.isAndroid) return true;

    final deviceInfo = DeviceInfoPlugin();
    final androidInfo = await deviceInfo.androidInfo;
    final sdkInt = androidInfo.version.sdkInt;

    if (sdkInt >= 30) {
      return await Permission.manageExternalStorage.isGranted;
    } else {
      return await Permission.storage.isGranted;
    }
  }

  static Future<bool> _showSettingsDialog(BuildContext context) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.folder_off, size: 48),
        title: const Text('Storage Permission Required'),
        content: const Text(
          'File Manager needs access to your storage to browse and manage files. '
          'The permission was denied. Please grant storage access in Settings.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(context, true);
              await openAppSettings();
            },
            child: const Text('Open Settings'),
          ),
        ],
      ),
    );
    return result ?? false;
  }
}
