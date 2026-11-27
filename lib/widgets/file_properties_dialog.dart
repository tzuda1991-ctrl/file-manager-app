import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';

import '../models/file_entry.dart';
import '../providers/file_manager_provider.dart';
import '../services/privileged_fs_service.dart';
import '../utils/file_utils.dart';

class FilePropertiesDialog extends StatefulWidget {
  final FileEntry entity;

  const FilePropertiesDialog({super.key, required this.entity});

  static Future<void> show(BuildContext context, FileEntry entity) {
    final provider = context.read<FileManagerProvider>();
    return showDialog<void>(
      context: context,
      builder: (_) => ChangeNotifierProvider.value(
        value: provider,
        child: FilePropertiesDialog(entity: entity),
      ),
    );
  }

  @override
  State<FilePropertiesDialog> createState() => _FilePropertiesDialogState();
}

class _FilePropertiesDialogState extends State<FilePropertiesDialog> {
  FileHashResult? _hashes;
  bool _loadingHashes = false;
  ApkInfoResult? _apkInfo;
  bool _loadingApk = false;
  FolderStatsResult? _folderStats;
  bool _loadingFolderStats = false;

  @override
  void initState() {
    super.initState();
    if (!widget.entity.isDirectory &&
        FileUtils.isApkFile(widget.entity.extension)) {
      _loadApkInfo();
    }
  }

  Future<void> _loadHashes() async {
    setState(() => _loadingHashes = true);
    final res = await PrivilegedFsService.computeFileHashes(widget.entity.path);
    if (!mounted) return;
    setState(() {
      _hashes = res;
      _loadingHashes = false;
    });
  }

  Future<void> _loadApkInfo() async {
    setState(() => _loadingApk = true);
    final res = await PrivilegedFsService.getApkInfo(widget.entity.path);
    if (!mounted) return;
    setState(() {
      _apkInfo = res;
      _loadingApk = false;
    });
  }

  Future<void> _loadFolderStats() async {
    setState(() => _loadingFolderStats = true);
    final res = await PrivilegedFsService.computeFolderStats(
      widget.entity.path,
    );
    if (!mounted) return;
    setState(() {
      _folderStats = res;
      _loadingFolderStats = false;
    });
  }

  void _copyValue(String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copied'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    FileStat? stat;
    if (widget.entity.source == AccessSource.local &&
        !FileUtils.isRestrictedAndroidPath(widget.entity.path)) {
      try {
        stat = widget.entity.isDirectory
            ? Directory(widget.entity.path).statSync()
            : File(widget.entity.path).statSync();
      } catch (_) {}
    }

    final ext = widget.entity.extension.toUpperCase();
    final sourceLabel = switch (widget.entity.source) {
      AccessSource.shizuku => 'Shizuku (UID 2000)',
      AccessSource.saf => 'SAF (Document Tree)',
      AccessSource.local => 'Local Storage',
    };

    return AlertDialog(
      icon: const Icon(Icons.info_outline),
      title: const Text('Properties'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _row('Name', widget.entity.name),
              _row('Path', widget.entity.path, copyable: true),
              _row('Access', sourceLabel),
              _row(
                'Type',
                widget.entity.isDirectory
                    ? 'Folder'
                    : ext.isEmpty
                    ? 'File'
                    : '$ext File',
              ),
              if (!widget.entity.isDirectory)
                _row(
                  'Size',
                  '${FileUtils.formatFileSize(widget.entity.size)} (${widget.entity.size} B)',
                ),
              _row(
                'Modified',
                FileUtils.formatDate(stat?.modified ?? widget.entity.modified),
              ),
              if (stat != null)
                _row('Permissions', stat.modeString())
              else if (widget.entity.modeString != null)
                _row('Permissions', widget.entity.modeString!),
              if (widget.entity.isDirectory) ...[
                const Divider(height: 20),
                Row(
                  children: [
                    Text(
                      'Folder Size',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    if (_folderStats == null && !_loadingFolderStats)
                      TextButton.icon(
                        onPressed: _loadFolderStats,
                        icon: const Icon(Icons.calculate_outlined, size: 18),
                        label: const Text('Calculate'),
                      ),
                  ],
                ),
                if (_loadingFolderStats)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: LinearProgressIndicator(),
                  )
                else if (_folderStats != null && _folderStats!.ok) ...[
                  _row(
                    'Total Size',
                    '${FileUtils.formatFileSize(_folderStats!.totalBytes)} (${_folderStats!.totalBytes} B)',
                  ),
                  _row(
                    'Contents',
                    '${_folderStats!.folderCount} folders, ${_folderStats!.fileCount} files',
                  ),
                ] else if (_folderStats != null)
                  Text(
                    _folderStats!.error ?? 'Could not calculate size',
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
              ],
              if (!widget.entity.isDirectory &&
                  FileUtils.isApkFile(widget.entity.extension)) ...[
                const Divider(height: 20),
                Text(
                  'APK Info',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                if (_loadingApk)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: LinearProgressIndicator(),
                  )
                else if (_apkInfo != null && _apkInfo!.ok) ...[
                  _row('App Name', _apkInfo!.appName ?? '-'),
                  _row('Package', _apkInfo!.packageName ?? '-', copyable: true),
                  _row(
                    'Version',
                    '${_apkInfo!.versionName ?? ""} (${_apkInfo!.versionCode ?? 0})',
                  ),
                  _row(
                    'SDK',
                    'min ${_apkInfo!.minSdk ?? 0} / target ${_apkInfo!.targetSdk ?? 0}',
                  ),
                  const SizedBox(height: 6),
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      final provider = context.read<FileManagerProvider>();
                      final p = await provider.getReadablePathForAction(
                        widget.entity,
                      );
                      if (p != null) {
                        OpenFilex.open(p);
                      }
                    },
                    icon: const Icon(Icons.install_mobile),
                    label: const Text('Install / Open APK'),
                  ),
                ] else if (_apkInfo != null)
                  Text(
                    _apkInfo!.error ?? 'Could not parse APK',
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
              ],
              if (!widget.entity.isDirectory) ...[
                const Divider(height: 20),
                Row(
                  children: [
                    Text(
                      'Checksums',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    if (_hashes == null && !_loadingHashes)
                      TextButton.icon(
                        onPressed: _loadHashes,
                        icon: const Icon(Icons.fingerprint, size: 18),
                        label: const Text('Calculate'),
                      ),
                  ],
                ),
                if (_loadingHashes)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: LinearProgressIndicator(),
                  )
                else if (_hashes != null && _hashes!.ok) ...[
                  _row('MD5', _hashes!.md5 ?? '', copyable: true),
                  _row('SHA-1', _hashes!.sha1 ?? '', copyable: true),
                  _row('SHA-256', _hashes!.sha256 ?? '', copyable: true),
                  _row('CRC32', _hashes!.crc32 ?? '', copyable: true),
                ] else if (_hashes != null)
                  Text(
                    _hashes!.error ?? 'Hash failed',
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _row(String label, String value, {bool copyable = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 82,
            child: Text(
              label,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
              ),
            ),
          ),
          Expanded(
            child: InkWell(
              onTap: copyable ? () => _copyValue(label, value) : null,
              child: SelectableText(
                value,
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
