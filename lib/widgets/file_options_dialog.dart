import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/file_entry.dart';
import '../providers/file_manager_provider.dart';
import '../utils/file_utils.dart';
import '../widgets/path_transfer_dialog.dart';
import '../widgets/rename_dialog.dart';

class FileOptionsDialog extends StatelessWidget {
  final FileEntry entity;
  final BuildContext parentContext;

  const FileOptionsDialog({
    super.key,
    required this.entity,
    required this.parentContext,
  });

  static Future<void> show(BuildContext context, FileEntry entity) {
    return showModalBottomSheet(
      context: context,
      builder: (_) => ChangeNotifierProvider.value(
        value: context.read<FileManagerProvider>(),
        child: FileOptionsDialog(entity: entity, parentContext: context),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final provider = context.read<FileManagerProvider>();
    final ext = entity.extension;

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 12, bottom: 8),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: theme.colorScheme.onSurfaceVariant.withOpacity(0.4),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: entity.isDirectory
                        ? theme.colorScheme.primaryContainer
                        : FileUtils.getFileColor(ext).withOpacity(0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    entity.isDirectory
                        ? Icons.folder_rounded
                        : FileUtils.getFileIcon(ext),
                    color: entity.isDirectory
                        ? theme.colorScheme.primary
                        : FileUtils.getFileColor(ext),
                    size: 28,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entity.name,
                        style: theme.textTheme.titleSmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        entity.isDirectory
                            ? 'Folder'
                            : '${ext.isEmpty ? 'FILE' : ext.toUpperCase()} • ${FileUtils.formatFileSize(entity.size)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  if (!entity.isDirectory)
                    ListTile(
                      leading: const Icon(Icons.open_in_new),
                      title: const Text('Open'),
                      onTap: () async {
                        Navigator.pop(context);
                        final path = await provider.getReadablePathForAction(
                          entity,
                        );
                        if (path != null) {
                          OpenFilex.open(path);
                        } else if (parentContext.mounted) {
                          ScaffoldMessenger.of(parentContext).showSnackBar(
                            const SnackBar(
                              content: Text('Could not open restricted file'),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      },
                    ),
                  ListTile(
                    leading: const Icon(Icons.copy),
                    title: const Text('Copy'),
                    onTap: () async {
                      Navigator.pop(context);
                      await provider.copyItems([entity.path]);
                      if (parentContext.mounted) {
                        ScaffoldMessenger.of(parentContext).showSnackBar(
                          const SnackBar(
                            content: Text('Copied to clipboard'),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.drive_file_move_outline),
                    title: const Text('Move'),
                    onTap: () async {
                      Navigator.pop(context);
                      await provider.moveItems([entity.path]);
                      if (parentContext.mounted) {
                        ScaffoldMessenger.of(parentContext).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Marked for move — navigate to destination and paste',
                            ),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.send_to_mobile_outlined),
                    title: const Text('Copy / Move to Path...'),
                    onTap: () {
                      Navigator.pop(context);
                      if (parentContext.mounted) {
                        PathTransferDialog.show(
                          parentContext,
                          sourcePaths: [entity.path],
                        );
                      }
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.edit),
                    title: const Text('Rename'),
                    onTap: () async {
                      Navigator.pop(context);
                      if (!parentContext.mounted) return;
                      final newName = await RenameDialog.show(
                        parentContext,
                        entity.name,
                      );
                      if (newName != null &&
                          newName != entity.name &&
                          parentContext.mounted) {
                        final success = await provider.renameItem(
                          entity.path,
                          newName,
                        );
                        if (!success && parentContext.mounted) {
                          ScaffoldMessenger.of(parentContext).showSnackBar(
                            SnackBar(
                              content: Text(provider.error ?? 'Rename failed'),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                          provider.clearError();
                        }
                      }
                    },
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.delete_outline,
                      color: theme.colorScheme.error,
                    ),
                    title: Text(
                      'Delete',
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                    onTap: () async {
                      Navigator.pop(context);
                      if (!parentContext.mounted) return;
                      final confirm = await showDialog<bool>(
                        context: parentContext,
                        builder: (ctx) => AlertDialog(
                          icon: const Icon(Icons.delete_forever),
                          title: const Text('Delete'),
                          content: Text(
                            'Are you sure you want to delete "${entity.name}"? This action cannot be undone.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: const Text('Cancel'),
                            ),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: theme.colorScheme.error,
                              ),
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('Delete'),
                            ),
                          ],
                        ),
                      );
                      if (confirm == true) {
                        await provider.deleteItems([entity.path]);
                        if (provider.error != null && parentContext.mounted) {
                          ScaffoldMessenger.of(parentContext).showSnackBar(
                            SnackBar(
                              content: Text(provider.error!),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                          provider.clearError();
                        }
                      }
                    },
                  ),
                  if (!entity.isDirectory)
                    ListTile(
                      leading: const Icon(Icons.share),
                      title: const Text('Share'),
                      onTap: () async {
                        Navigator.pop(context);
                        final path = await provider.getReadablePathForAction(
                          entity,
                        );
                        if (path != null) {
                          Share.shareXFiles([XFile(path)]);
                        } else if (parentContext.mounted) {
                          ScaffoldMessenger.of(parentContext).showSnackBar(
                            const SnackBar(
                              content: Text('Could not share restricted file'),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      },
                    ),
                  ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: const Text('Properties'),
                    onTap: () {
                      Navigator.pop(context);
                      if (parentContext.mounted) {
                        _showProperties(parentContext);
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showProperties(BuildContext context) {
    FileStat? stat;
    if (entity.source == AccessSource.local &&
        !FileUtils.isRestrictedAndroidPath(entity.path)) {
      try {
        stat = entity.isDirectory
            ? Directory(entity.path).statSync()
            : File(entity.path).statSync();
      } catch (_) {}
    }

    final ext = entity.extension.toUpperCase();
    final sourceLabel = switch (entity.source) {
      AccessSource.shizuku => 'Shizuku',
      AccessSource.saf => 'SAF (Document Tree)',
      AccessSource.local => 'Local Storage',
    };

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.info_outline),
        title: const Text('Properties'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _propertyRow('Name', entity.name),
              _propertyRow('Path', entity.path),
              _propertyRow('Access', sourceLabel),
              _propertyRow(
                'Type',
                entity.isDirectory
                    ? 'Folder'
                    : ext.isEmpty
                    ? 'File'
                    : '$ext File',
              ),
              if (!entity.isDirectory)
                _propertyRow('Size', FileUtils.formatFileSize(entity.size)),
              _propertyRow(
                'Modified',
                FileUtils.formatDate(stat?.modified ?? entity.modified),
              ),
              if (stat != null) ...[
                _propertyRow('Accessed', FileUtils.formatDate(stat.accessed)),
                _propertyRow('Changed', FileUtils.formatDate(stat.changed)),
                _propertyRow('Permissions', stat.modeString()),
              ] else if (entity.modeString != null) ...[
                _propertyRow('Permissions', entity.modeString!),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _propertyRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
          Expanded(
            child: SelectableText(value, style: const TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
  }
}
