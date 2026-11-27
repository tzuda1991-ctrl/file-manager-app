import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/file_manager_provider.dart';

class SortDialog extends StatelessWidget {
  const SortDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog(context: context, builder: (_) => const SortDialog());
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FileManagerProvider>();
    final theme = Theme.of(context);

    return AlertDialog(
      title: const Text('Sort By'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildSortOption(
            context,
            icon: Icons.sort_by_alpha,
            title: 'Name',
            subtitle: provider.sortField == SortField.name
                ? (provider.sortOrder == SortOrder.ascending
                      ? 'A → Z'
                      : 'Z → A')
                : null,
            field: SortField.name,
            isSelected: provider.sortField == SortField.name,
            theme: theme,
          ),
          _buildSortOption(
            context,
            icon: Icons.storage,
            title: 'Size',
            subtitle: provider.sortField == SortField.size
                ? (provider.sortOrder == SortOrder.ascending
                      ? 'Small → Large'
                      : 'Large → Small')
                : null,
            field: SortField.size,
            isSelected: provider.sortField == SortField.size,
            theme: theme,
          ),
          _buildSortOption(
            context,
            icon: Icons.calendar_today,
            title: 'Date',
            subtitle: provider.sortField == SortField.date
                ? (provider.sortOrder == SortOrder.ascending
                      ? 'Oldest first'
                      : 'Newest first')
                : null,
            field: SortField.date,
            isSelected: provider.sortField == SortField.date,
            theme: theme,
          ),
          _buildSortOption(
            context,
            icon: Icons.extension,
            title: 'Type',
            subtitle: provider.sortField == SortField.type
                ? (provider.sortOrder == SortOrder.ascending
                      ? 'A → Z'
                      : 'Z → A')
                : null,
            field: SortField.type,
            isSelected: provider.sortField == SortField.type,
            theme: theme,
          ),
          const Divider(height: 24),
          SwitchListTile(
            title: const Text('Folders first'),
            value: provider.foldersFirst,
            onChanged: (value) {
              provider.setFoldersFirst(value);
            },
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _buildSortOption(
    BuildContext context, {
    required IconData icon,
    required String title,
    String? subtitle,
    required SortField field,
    required bool isSelected,
    required ThemeData theme,
  }) {
    return ListTile(
      leading: Icon(icon, color: isSelected ? theme.colorScheme.primary : null),
      title: Text(
        title,
        style: TextStyle(
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          color: isSelected ? theme.colorScheme.primary : null,
        ),
      ),
      subtitle: subtitle != null ? Text(subtitle) : null,
      trailing: isSelected
          ? Icon(
              context.read<FileManagerProvider>().sortOrder ==
                      SortOrder.ascending
                  ? Icons.arrow_upward
                  : Icons.arrow_downward,
              color: theme.colorScheme.primary,
              size: 20,
            )
          : null,
      contentPadding: EdgeInsets.zero,
      dense: true,
      onTap: () {
        context.read<FileManagerProvider>().setSortField(field);
      },
    );
  }
}
