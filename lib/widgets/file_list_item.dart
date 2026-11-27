import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/file_entry.dart';
import '../providers/file_manager_provider.dart';
import '../utils/file_utils.dart';
import '../widgets/file_options_dialog.dart';

class FileListItem extends StatelessWidget {
  final FileEntry entity;

  const FileListItem({super.key, required this.entity});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FileManagerProvider>();
    final theme = Theme.of(context);
    final isSelected = provider.selectedPaths.contains(entity.path);
    final isSelectionMode = provider.isSelectionMode;
    final ext = entity.extension;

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
          } else if (entity.isDirectory) {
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
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: entity.isDirectory
                      ? theme.colorScheme.primaryContainer
                      : FileUtils.getFileColor(ext).withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  entity.isDirectory
                      ? Icons.folder_rounded
                      : FileUtils.getFileIcon(ext),
                  color: entity.isDirectory
                      ? theme.colorScheme.primary
                      : FileUtils.getFileColor(ext),
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entity.name,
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
              if (isSelectionMode)
                Checkbox(
                  value: isSelected,
                  onChanged: (_) => provider.toggleSelect(entity.path),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                )
              else if (!entity.isDirectory)
                IconButton(
                  icon: const Icon(Icons.more_vert, size: 20),
                  onPressed: () => FileOptionsDialog.show(context, entity),
                  visualDensity: VisualDensity.compact,
                )
              else
                IconButton(
                  icon: Icon(
                    Icons.more_vert,
                    size: 20,
                    color: theme.colorScheme.onSurfaceVariant.withOpacity(0.7),
                  ),
                  onPressed: () => FileOptionsDialog.show(context, entity),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _buildSubtitle(FileManagerProvider provider) {
    if (entity.isDirectory) {
      final count = provider.getDirectoryItemCount(entity);
      if (count >= 0) {
        return '$count item${count == 1 ? '' : 's'}';
      }
      if (entity.modified.year > 1970) {
        return 'Folder  •  ${FileUtils.formatDate(entity.modified)}';
      }
      return 'Folder';
    } else {
      final size = FileUtils.formatFileSize(entity.size);
      final date = FileUtils.formatDate(entity.modified);
      return '$size  •  $date';
    }
  }
}
