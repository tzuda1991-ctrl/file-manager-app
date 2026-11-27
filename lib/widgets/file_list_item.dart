import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/file_manager_provider.dart';
import '../utils/file_utils.dart';
import '../widgets/file_options_dialog.dart';

class FileListItem extends StatelessWidget {
  final FileSystemEntity entity;

  const FileListItem({super.key, required this.entity});

  String get _name => entity.path.split(Platform.pathSeparator).last;
  bool get _isDirectory => entity is Directory;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FileManagerProvider>();
    final theme = Theme.of(context);
    final isSelected = provider.selectedPaths.contains(entity.path);
    final isSelectionMode = provider.isSelectionMode;
    final ext = FileUtils.getFileExtension(entity.path);

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      color: isSelected
          ? theme.colorScheme.primaryContainer.withOpacity(0.5)
          : theme.colorScheme.surfaceContainerLow,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          if (isSelectionMode) {
            provider.toggleSelect(entity.path);
          } else if (_isDirectory) {
            provider.navigateTo(entity.path);
          } else {
            FileOptionsDialog.show(context, entity);
          }
        },
        onLongPress: () {
          if (!isSelectionMode) {
            provider.toggleSelect(entity.path);
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              // Icon
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: _isDirectory
                      ? theme.colorScheme.primaryContainer
                      : FileUtils.getFileColor(ext).withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  _isDirectory
                      ? Icons.folder_rounded
                      : FileUtils.getFileIcon(ext),
                  color: _isDirectory
                      ? theme.colorScheme.primary
                      : FileUtils.getFileColor(ext),
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              // Name and subtitle
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _name,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _buildSubtitle(provider),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              // Trailing
              if (isSelectionMode)
                Checkbox(
                  value: isSelected,
                  onChanged: (_) => provider.toggleSelect(entity.path),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                )
              else if (!_isDirectory)
                IconButton(
                  icon: const Icon(Icons.more_vert, size: 20),
                  onPressed: () => FileOptionsDialog.show(context, entity),
                  visualDensity: VisualDensity.compact,
                )
              else
                Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: theme.colorScheme.onSurfaceVariant.withOpacity(0.5),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _buildSubtitle(FileManagerProvider provider) {
    if (_isDirectory) {
      final count = provider.getDirectoryItemCount(entity as Directory);
      return '$count item${count == 1 ? '' : 's'}';
    } else {
      final size = FileUtils.formatFileSize(provider.getFileSize(entity));
      final date = FileUtils.formatDate(provider.getFileDate(entity));
      return '$size  •  $date';
    }
  }
}
