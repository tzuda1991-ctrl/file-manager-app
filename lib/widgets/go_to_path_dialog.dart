import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/file_manager_provider.dart';
import '../utils/file_utils.dart';

class GoToPathDialog extends StatefulWidget {
  const GoToPathDialog({super.key});

  static Future<void> show(BuildContext context) {
    final provider = context.read<FileManagerProvider>();
    return showDialog<void>(
      context: context,
      builder: (_) => ChangeNotifierProvider.value(
        value: provider,
        child: const GoToPathDialog(),
      ),
    );
  }

  @override
  State<GoToPathDialog> createState() => _GoToPathDialogState();
}

class _GoToPathDialogState extends State<GoToPathDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _pathController;
  String? _error;

  @override
  void initState() {
    super.initState();
    final provider = context.read<FileManagerProvider>();
    _pathController = TextEditingController(text: provider.currentPath);
  }

  @override
  void dispose() {
    _pathController.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final provider = context.read<FileManagerProvider>();
    final ok = await provider.navigateToCustomPath(_pathController.text);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() {
        _error = provider.error ?? 'Could not open path';
      });
      provider.clearError();
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.read<FileManagerProvider>();
    final theme = Theme.of(context);
    final quickPaths = FileUtils.getQuickDestinationPaths(provider.homePath);

    return AlertDialog(
      icon: const Icon(Icons.folder_open),
      title: const Text('Go to Path'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: _pathController,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Folder Path',
                    hintText: '/storage/emulated/0',
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () => _pathController.clear(),
                    ),
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Enter a path' : null,
                  onFieldSubmitted: (_) => _go(),
                ),
                const SizedBox(height: 12),
                Text(
                  'Storage & Quick Folders',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: quickPaths.map((entry) {
                    return ActionChip(
                      label: Text(entry.key),
                      onPressed: () {
                        _pathController.text = entry.value;
                      },
                    );
                  }).toList(),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _go, child: const Text('Open')),
      ],
    );
  }
}
