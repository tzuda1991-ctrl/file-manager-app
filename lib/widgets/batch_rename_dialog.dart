import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/file_manager_provider.dart';
import '../utils/file_utils.dart';

class BatchRenameDialog extends StatefulWidget {
  final List<String> targetPaths;

  const BatchRenameDialog({super.key, required this.targetPaths});

  static Future<void> show(BuildContext context, List<String> targetPaths) {
    final provider = context.read<FileManagerProvider>();
    return showDialog<void>(
      context: context,
      builder: (_) => ChangeNotifierProvider.value(
        value: provider,
        child: BatchRenameDialog(targetPaths: targetPaths),
      ),
    );
  }

  @override
  State<BatchRenameDialog> createState() => _BatchRenameDialogState();
}

class _BatchRenameDialogState extends State<BatchRenameDialog> {
  final _findController = TextEditingController();
  final _replaceController = TextEditingController();
  final _prefixController = TextEditingController();
  final _suffixController = TextEditingController();
  bool _addNumbering = false;
  bool _isApplying = false;

  @override
  void dispose() {
    _findController.dispose();
    _replaceController.dispose();
    _prefixController.dispose();
    _suffixController.dispose();
    super.dispose();
  }

  List<MapEntry<String, String>> _buildPreview() {
    final result = <MapEntry<String, String>>[];
    final find = _findController.text;
    final replace = _replaceController.text;
    final prefix = _prefixController.text;
    final suffix = _suffixController.text;

    for (var i = 0; i < widget.targetPaths.length; i++) {
      final path = widget.targetPaths[i];
      final oldName = FileUtils.getFileName(path);
      final dot = oldName.lastIndexOf('.');
      final hasExt = dot > 0;
      var stem = hasExt ? oldName.substring(0, dot) : oldName;
      final ext = hasExt ? oldName.substring(dot) : '';

      if (find.isNotEmpty) {
        stem = stem.replaceAll(find, replace);
      }
      final numTag = _addNumbering
          ? '_${(i + 1).toString().padLeft(3, '0')}'
          : '';
      final newName = '$prefix$stem$suffix$numTag$ext';
      result.add(MapEntry(path, newName));
    }
    return result;
  }

  Future<void> _apply() async {
    setState(() => _isApplying = true);
    final provider = context.read<FileManagerProvider>();
    final pairs = _buildPreview();
    final renamedCount = await provider.batchRename(pairs);
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Renamed $renamedCount item(s)'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final previews = _buildPreview();

    return AlertDialog(
      icon: const Icon(Icons.drive_file_rename_outline),
      title: Text('Batch Rename (${widget.targetPaths.length})'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _findController,
                enabled: !_isApplying,
                decoration: const InputDecoration(
                  labelText: 'Find text (in name)',
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _replaceController,
                enabled: !_isApplying,
                decoration: const InputDecoration(
                  labelText: 'Replace with',
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _prefixController,
                      enabled: !_isApplying,
                      decoration: const InputDecoration(
                        labelText: 'Prefix',
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _suffixController,
                      enabled: !_isApplying,
                      decoration: const InputDecoration(
                        labelText: 'Suffix',
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
              CheckboxListTile(
                value: _addNumbering,
                onChanged: _isApplying
                    ? null
                    : (v) => setState(() => _addNumbering = v ?? false),
                title: const Text('Append numbering (_001, _002...)'),
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
              const Divider(),
              Text(
                'Preview',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                constraints: const BoxConstraints(maxHeight: 150),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: previews.length,
                  itemBuilder: (_, idx) {
                    final oldName = FileUtils.getFileName(previews[idx].key);
                    final newName = previews[idx].value;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        '$oldName  →  $newName',
                        style: theme.textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isApplying ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isApplying ? null : _apply,
          child: const Text('Rename All'),
        ),
      ],
    );
  }
}
