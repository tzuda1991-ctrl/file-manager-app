import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/file_entry.dart';
import '../models/pane_state.dart';
import '../providers/file_manager_provider.dart';
import '../screens/hex_viewer_screen.dart';
import '../screens/image_viewer_screen.dart';
import '../screens/text_editor_screen.dart';
import '../screens/zip_viewer_screen.dart';
import '../utils/file_utils.dart';
import '../widgets/file_properties_dialog.dart';
import '../widgets/path_transfer_dialog.dart';
import '../widgets/rename_dialog.dart';
import '../widgets/zip_dialogs.dart';

class FileOptionsDialog extends StatelessWidget {
  final FileEntry entity;
  final BuildContext parentContext;
  final PaneState? pane;

  const FileOptionsDialog({
    super.key,
    required this.entity,
    required this.parentContext,
    this.pane,
  });

  static Future<void> show(
    BuildContext context,
    FileEntry entity, {
    PaneState? pane,
  }) {
    final provider = context.read<FileManagerProvider>();
    if (pane != null) {
      provider.setActivePane(pane.id);
    }
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => ChangeNotifierProvider.value(
        value: provider,
        child: FileOptionsDialog(
          entity: entity,
          parentContext: context,
          pane: pane,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final provider = context.read<FileManagerProvider>();
    final ext = entity.extension;
    final showDualActions = provider.isDualPane;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.78,
        ),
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
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: entity.isDirectory
                          ? theme.colorScheme.primaryContainer
                          : FileUtils.getFileColor(ext).withOpacity(0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      entity.isDirectory
                          ? Icons.folder_rounded
                          : FileUtils.getFileIcon(ext),
                      color: entity.isDirectory
                          ? theme.colorScheme.primary
                          : FileUtils.getFileColor(ext),
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 14),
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
                    if (!entity.isDirectory)
                      ListTile(
                        leading: const Icon(Icons.edit_note),
                        title: Text(
                          FileUtils.isEditableTextFile(ext)
                              ? 'Edit in Code / Text Editor'
                              : 'Open as Text',
                        ),
                        onTap: () {
                          Navigator.pop(context);
                          if (!parentContext.mounted) return;
                          Navigator.push(
                            parentContext,
                            MaterialPageRoute(
                              builder: (_) => ChangeNotifierProvider.value(
                                value: provider,
                                child: TextEditorScreen(entry: entity),
                              ),
                            ),
                          );
                        },
                      ),
                    if (!entity.isDirectory && FileUtils.isImageFile(ext))
                      ListTile(
                        leading: const Icon(Icons.image_outlined),
                        title: const Text('View Image'),
                        onTap: () {
                          Navigator.pop(context);
                          if (!parentContext.mounted) return;
                          Navigator.push(
                            parentContext,
                            MaterialPageRoute(
                              builder: (_) => ChangeNotifierProvider.value(
                                value: provider,
                                child: ImageViewerScreen(images: [entity]),
                              ),
                            ),
                          );
                        },
                      ),
                    if (!entity.isDirectory)
                      ListTile(
                        leading: const Icon(Icons.data_object),
                        title: const Text('Hex Viewer'),
                        onTap: () {
                          Navigator.pop(context);
                          if (!parentContext.mounted) return;
                          Navigator.push(
                            parentContext,
                            MaterialPageRoute(
                              builder: (_) => ChangeNotifierProvider.value(
                                value: provider,
                                child: HexViewerScreen(entry: entity),
                              ),
                            ),
                          );
                        },
                      ),
                    if (showDualActions) ...[
                      ListTile(
                        leading: const Icon(Icons.file_copy_outlined),
                        title: const Text('Copy to Other Pane'),
                        subtitle: Text(
                          provider.inactivePane.currentPath,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () async {
                          Navigator.pop(context);
                          final res = await provider.transferToOtherPane(
                            sourcePaths: [entity.path],
                            operation: ClipboardOperation.copy,
                          );
                          if (parentContext.mounted) {
                            ScaffoldMessenger.of(parentContext).showSnackBar(
                              SnackBar(
                                content: Text(
                                  res.hasError
                                      ? res.errorMessage!
                                      : 'Copied "${entity.name}" to other pane',
                                ),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        },
                      ),
                      ListTile(
                        leading: const Icon(Icons.drive_file_move),
                        title: const Text('Move to Other Pane'),
                        subtitle: Text(
                          provider.inactivePane.currentPath,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () async {
                          Navigator.pop(context);
                          final res = await provider.transferToOtherPane(
                            sourcePaths: [entity.path],
                            operation: ClipboardOperation.move,
                          );
                          if (parentContext.mounted) {
                            ScaffoldMessenger.of(parentContext).showSnackBar(
                              SnackBar(
                                content: Text(
                                  res.hasError
                                      ? res.errorMessage!
                                      : 'Moved "${entity.name}" to other pane',
                                ),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        },
                      ),
                    ],
                    ListTile(
                      leading: const Icon(Icons.copy),
                      title: const Text('Copy to Clipboard'),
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
                      title: const Text('Move (Clipboard)'),
                      onTap: () async {
                        Navigator.pop(context);
                        await provider.moveItems([entity.path]);
                        if (parentContext.mounted) {
                          ScaffoldMessenger.of(parentContext).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Marked for move — open destination & tap + → Paste',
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
                    if (!entity.isDirectory && FileUtils.isZipFile(ext)) ...[
                      ListTile(
                        leading: const Icon(Icons.folder_open),
                        title: const Text('Browse ZIP Contents'),
                        onTap: () {
                          Navigator.pop(context);
                          if (!parentContext.mounted) return;
                          Navigator.push(
                            parentContext,
                            MaterialPageRoute(
                              builder: (_) => ChangeNotifierProvider.value(
                                value: provider,
                                child: ZipViewerScreen(entry: entity),
                              ),
                            ),
                          );
                        },
                      ),
                      ListTile(
                        leading: const Icon(Icons.unarchive_outlined),
                        title: const Text('Extract ZIP...'),
                        onTap: () {
                          Navigator.pop(context);
                          if (parentContext.mounted) {
                            UnzipDialog.show(parentContext, entity.path);
                          }
                        },
                      ),
                    ],
                    ListTile(
                      leading: const Icon(Icons.folder_zip_outlined),
                      title: const Text('Compress to ZIP...'),
                      onTap: () {
                        Navigator.pop(context);
                        if (parentContext.mounted) {
                          ZipCompressDialog.show(parentContext, [entity.path]);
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
                                content: Text(
                                  provider.error ?? 'Rename failed',
                                ),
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
                              'Are you sure you want to delete "${entity.name}"? This cannot be undone.',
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
                                content: Text(
                                  'Could not share restricted file',
                                ),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        },
                      ),
                    ListTile(
                      leading: const Icon(Icons.info_outline),
                      title: Text(
                        FileUtils.isApkFile(ext)
                            ? 'Properties, Hash & APK Info'
                            : 'Properties & Checksums',
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        if (parentContext.mounted) {
                          FilePropertiesDialog.show(parentContext, entity);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
