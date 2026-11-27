import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/file_manager_provider.dart';
import '../utils/file_utils.dart';

class ZipCompressDialog extends StatefulWidget {
  final List<String> sourcePaths;

  const ZipCompressDialog({super.key, required this.sourcePaths});

  static Future<void> show(BuildContext context, List<String> sourcePaths) {
    final provider = context.read<FileManagerProvider>();
    return showDialog<void>(
      context: context,
      builder: (_) => ChangeNotifierProvider.value(
        value: provider,
        child: ZipCompressDialog(sourcePaths: sourcePaths),
      ),
    );
  }

  @override
  State<ZipCompressDialog> createState() => _ZipCompressDialogState();
}

class _ZipCompressDialogState extends State<ZipCompressDialog> {
  late final TextEditingController _nameController;
  bool _saveToOtherPane = false;
  bool _isWorking = false;

  @override
  void initState() {
    super.initState();
    final baseName = widget.sourcePaths.length == 1
        ? FileUtils.getFileName(widget.sourcePaths.first)
        : 'archive_${DateTime.now().millisecondsSinceEpoch ~/ 1000}';
    final clean = baseName.endsWith('.zip') ? baseName : '$baseName.zip';
    _nameController = TextEditingController(text: clean);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _compress() async {
    var name = _nameController.text.trim();
    if (name.isEmpty) return;
    if (!name.toLowerCase().endsWith('.zip')) {
      name = '$name.zip';
    }
    setState(() => _isWorking = true);
    final provider = context.read<FileManagerProvider>();
    final destDir = _saveToOtherPane
        ? provider.inactivePane.currentPath
        : provider.activePane.currentPath;
    final destZip = FileUtils.joinPath(destDir, name);

    final res = await provider.zipItems(widget.sourcePaths, destZip);
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.ok ? 'Created $name' : (res.error ?? 'ZIP compression failed'),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.read<FileManagerProvider>();
    return AlertDialog(
      icon: const Icon(Icons.folder_zip_outlined),
      title: Text('Compress (${widget.sourcePaths.length}) to ZIP'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameController,
            enabled: !_isWorking,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Archive name',
              hintText: 'archive.zip',
            ),
          ),
          if (provider.isDualPane) ...[
            const SizedBox(height: 8),
            SwitchListTile(
              value: _saveToOtherPane,
              onChanged: _isWorking
                  ? null
                  : (v) => setState(() => _saveToOtherPane = v),
              title: const Text('Save in other pane'),
              subtitle: Text(
                provider.inactivePane.currentPath,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _isWorking ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isWorking ? null : _compress,
          child: _isWorking
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Compress'),
        ),
      ],
    );
  }
}

class UnzipDialog extends StatefulWidget {
  final String zipPath;

  const UnzipDialog({super.key, required this.zipPath});

  static Future<void> show(BuildContext context, String zipPath) {
    final provider = context.read<FileManagerProvider>();
    return showDialog<void>(
      context: context,
      builder: (_) => ChangeNotifierProvider.value(
        value: provider,
        child: UnzipDialog(zipPath: zipPath),
      ),
    );
  }

  @override
  State<UnzipDialog> createState() => _UnzipDialogState();
}

class _UnzipDialogState extends State<UnzipDialog> {
  late final TextEditingController _destController;
  bool _isWorking = false;

  @override
  void initState() {
    super.initState();
    final provider = context.read<FileManagerProvider>();
    final zipName = FileUtils.getFileName(widget.zipPath);
    final folderName = zipName.toLowerCase().endsWith('.zip')
        ? zipName.substring(0, zipName.length - 4)
        : '${zipName}_extracted';
    _destController = TextEditingController(
      text: FileUtils.joinPath(provider.activePane.currentPath, folderName),
    );
  }

  @override
  void dispose() {
    _destController.dispose();
    super.dispose();
  }

  Future<void> _extract() async {
    final dest = _destController.text.trim();
    if (dest.isEmpty) return;
    setState(() => _isWorking = true);
    final provider = context.read<FileManagerProvider>();
    final res = await provider.unzipArchive(widget.zipPath, dest);
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.ok ? 'Extracted to $dest' : (res.error ?? 'Extraction failed'),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.read<FileManagerProvider>();
    return AlertDialog(
      icon: const Icon(Icons.unarchive_outlined),
      title: const Text('Extract ZIP'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _destController,
            enabled: !_isWorking,
            decoration: const InputDecoration(
              labelText: 'Destination Folder Path',
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            children: [
              ActionChip(
                label: const Text('Current Folder'),
                onPressed: _isWorking
                    ? null
                    : () => _destController.text =
                          provider.activePane.currentPath,
              ),
              if (provider.isDualPane)
                ActionChip(
                  label: const Text('Other Pane'),
                  onPressed: _isWorking
                      ? null
                      : () => _destController.text =
                            provider.inactivePane.currentPath,
                ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _isWorking ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isWorking ? null : _extract,
          child: _isWorking
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Extract'),
        ),
      ],
    );
  }
}
