import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/file_manager_provider.dart';
import '../utils/file_utils.dart';

class PathTransferDialog extends StatefulWidget {
  final List<String> sourcePaths;
  final ClipboardOperation? preferredOperation;

  const PathTransferDialog({
    super.key,
    this.sourcePaths = const [],
    this.preferredOperation,
  });

  static Future<void> show(
    BuildContext context, {
    List<String> sourcePaths = const [],
    ClipboardOperation? preferredOperation,
  }) {
    final provider = context.read<FileManagerProvider>();
    return showDialog<void>(
      context: context,
      builder: (_) => ChangeNotifierProvider.value(
        value: provider,
        child: PathTransferDialog(
          sourcePaths: sourcePaths,
          preferredOperation: preferredOperation,
        ),
      ),
    );
  }

  @override
  State<PathTransferDialog> createState() => _PathTransferDialogState();
}

class _PathTransferDialogState extends State<PathTransferDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _sourceController;
  late final TextEditingController _destController;
  bool _createMissingFolder = true;
  bool _isTransferring = false;
  String? _inlineError;

  bool get _hasPresetSources => widget.sourcePaths.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final provider = context.read<FileManagerProvider>();
    _sourceController = TextEditingController(
      text: _hasPresetSources ? '' : '${provider.currentPath}/',
    );
    _destController = TextEditingController(text: provider.currentPath);
  }

  @override
  void dispose() {
    _sourceController.dispose();
    _destController.dispose();
    super.dispose();
  }

  Future<void> _execute(ClipboardOperation operation) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isTransferring = true;
      _inlineError = null;
    });

    final provider = context.read<FileManagerProvider>();
    final sources = _hasPresetSources
        ? widget.sourcePaths
        : [_sourceController.text.trim()];
    final destination = _destController.text.trim();

    final result = await provider.copyOrMoveToPath(
      sourcePaths: sources,
      destinationPath: destination,
      operation: operation,
      createDestination: _createMissingFolder,
    );

    if (!mounted) return;

    if (result.hasError) {
      setState(() {
        _isTransferring = false;
        _inlineError = result.errorMessage;
      });
      return;
    }

    final normalizedDest = FileUtils.normalizePath(destination);
    final verb = operation == ClipboardOperation.copy ? 'Copied' : 'Moved';
    final msg = result.successCount > 0
        ? '$verb ${result.successCount} item${result.successCount == 1 ? '' : 's'} to $normalizedDest'
        : 'Already in destination folder';

    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: 'Open',
          onPressed: () {
            provider.navigateToCustomPath(normalizedDest);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.read<FileManagerProvider>();
    final theme = Theme.of(context);
    final quickPaths = FileUtils.getQuickDestinationPaths(provider.homePath);

    return AlertDialog(
      icon: const Icon(Icons.drive_file_move_outline),
      title: const Text('Copy / Move to Path'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_hasPresetSources) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      widget.sourcePaths.length == 1
                          ? 'Selected: ${FileUtils.getFileName(widget.sourcePaths.first)}'
                          : 'Selected: ${widget.sourcePaths.length} items',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ] else ...[
                  TextFormField(
                    controller: _sourceController,
                    enabled: !_isTransferring,
                    decoration: const InputDecoration(
                      labelText: 'Source File / Folder Path',
                      hintText: '/storage/emulated/0/Download/file.pdf',
                      prefixIcon: Icon(Icons.insert_drive_file_outlined),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Enter source file or folder path';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                ],
                TextFormField(
                  controller: _destController,
                  enabled: !_isTransferring,
                  autofocus: _hasPresetSources,
                  decoration: InputDecoration(
                    labelText: 'Destination Folder Path',
                    hintText: '/storage/emulated/0/Documents',
                    prefixIcon: const Icon(Icons.folder_outlined),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: _isTransferring
                          ? null
                          : () => _destController.clear(),
                    ),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Enter destination folder path';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                Text(
                  'Quick Paths',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (provider.isDualPane)
                      ActionChip(
                        label: const Text('Other Pane'),
                        onPressed: _isTransferring
                            ? null
                            : () {
                                _destController.text =
                                    provider.inactivePane.currentPath;
                              },
                      ),
                    ...quickPaths.map((entry) {
                      return ActionChip(
                        label: Text(entry.key),
                        onPressed: _isTransferring
                            ? null
                            : () {
                                _destController.text = entry.value;
                              },
                      );
                    }),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  value: _createMissingFolder,
                  onChanged: _isTransferring
                      ? null
                      : (v) => setState(() => _createMissingFolder = v),
                  title: const Text('Create folder if missing'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                ),
                if (_inlineError != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _inlineError!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onErrorContainer,
                      ),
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
          onPressed: _isTransferring ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        if (widget.preferredOperation != ClipboardOperation.move)
          OutlinedButton.icon(
            onPressed: _isTransferring
                ? null
                : () => _execute(ClipboardOperation.copy),
            icon: const Icon(Icons.copy, size: 18),
            label: const Text('Copy'),
          ),
        if (widget.preferredOperation != ClipboardOperation.copy)
          FilledButton.icon(
            onPressed: _isTransferring
                ? null
                : () => _execute(ClipboardOperation.move),
            icon: const Icon(Icons.drive_file_move_outline, size: 18),
            label: const Text('Move'),
          ),
      ],
    );
  }
}
