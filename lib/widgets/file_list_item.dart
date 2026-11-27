import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/file_entry.dart';
import '../models/pane_state.dart';
import '../providers/file_manager_provider.dart';
import '../utils/file_utils.dart';
import '../widgets/file_options_dialog.dart';

class FileListItem extends StatelessWidget {
  final FileEntry entity;
  final PaneState pane;
  final bool compact;

  const FileListItem({
    super.key,
    required this.entity,
    required this.pane,
    this.compact = true,
  });

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FileManagerProvider>();
    final theme = Theme.of(context);
    final isSelected = pane.selectedPaths.contains(entity.path);
    final isSelectionMode = pane.isSelectionMode;
    final ext = entity.extension;
    final isMtClassic = provider.themeStyle == AppThemeStyle.mtClassic;

    final folderColor = isMtClassic
        ? const Color(0xFF2B2B2B)
        : theme.colorScheme.primary;

    return Material(
      color: isSelected
          ? theme.colorScheme.primaryContainer.withOpacity(0.55)
          : Colors.transparent,
      child: InkWell(
        onTap: () {
          provider.setActivePane(pane.id);
          if (isSelectionMode) {
            provider.toggleSelect(entity.path, pane: pane);
          } else if (entity.isDirectory) {
            provider.navigateTo(entity.path, pane: pane);
          } else {
            FileOptionsDialog.show(context, entity, pane: pane);
          }
        },
        onLongPress: () {
          provider.setActivePane(pane.id);
          provider.toggleSelect(entity.path, pane: pane);
        },
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 14,
            vertical: compact ? 7 : 10,
          ),
          child: Row(
            children: [
              // Folder or File Icon (MT-style compact square/rounded icon)
              Container(
                width: compact ? 34 : 42,
                height: compact ? 34 : 42,
                decoration: BoxDecoration(
                  color: entity.isDirectory
                      ? (isMtClassic
                            ? folderColor
                            : theme.colorScheme.primaryContainer)
                      : FileUtils.getFileColor(ext).withOpacity(0.14),
                  borderRadius: BorderRadius.circular(compact ? 6 : 10),
                ),
                child: Icon(
                  entity.isDirectory
                      ? Icons.folder
                      : FileUtils.getFileIcon(ext),
                  color: entity.isDirectory
                      ? (isMtClassic ? Colors.white : theme.colorScheme.primary)
                      : FileUtils.getFileColor(ext),
                  size: compact ? 20 : 24,
                ),
              ),
              SizedBox(width: compact ? 8 : 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entity.name,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: compact ? 13 : 14.5,
                        fontWeight: FontWeight.w500,
                        height: 1.2,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _buildSubtitle(),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontSize: compact ? 10.5 : 12,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (isSelected)
                Icon(
                  Icons.check_circle,
                  size: compact ? 18 : 22,
                  color: theme.colorScheme.primary,
                )
              else if (!compact)
                IconButton(
                  icon: const Icon(Icons.more_vert, size: 20),
                  onPressed: () =>
                      FileOptionsDialog.show(context, entity, pane: pane),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _buildSubtitle() {
    final dateStr = FileUtils.formatCompactDate(entity.modified);
    if (entity.isDirectory) {
      return dateStr;
    }
    return '$dateStr • ${FileUtils.formatFileSize(entity.size)}';
  }
}
