import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/file_entry.dart';
import '../providers/file_manager_provider.dart';
import '../services/privileged_fs_service.dart';
import '../utils/file_utils.dart';
import '../widgets/zip_dialogs.dart';

class ZipViewerScreen extends StatefulWidget {
  final FileEntry entry;

  const ZipViewerScreen({super.key, required this.entry});

  @override
  State<ZipViewerScreen> createState() => _ZipViewerScreenState();
}

class _ZipViewerScreenState extends State<ZipViewerScreen> {
  bool _isLoading = true;
  String? _error;
  List<ZipEntryInfo> _allEntries = [];
  String _currentPrefix = '';
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final res = await PrivilegedFsService.listZipEntries(widget.entry.path);
    if (!mounted) return;
    if (!res.ok) {
      setState(() {
        _isLoading = false;
        _error = res.error ?? 'Failed to open ZIP';
      });
      return;
    }
    setState(() {
      _isLoading = false;
      _allEntries = res.entries;
    });
  }

  List<_ZipDisplayNode> _visibleNodes() {
    final dirs = <String, _ZipDisplayNode>{};
    final files = <_ZipDisplayNode>[];

    for (final e in _allEntries) {
      var name = e.name;
      if (name.startsWith('/')) name = name.substring(1);
      if (!name.startsWith(_currentPrefix)) continue;
      final rest = name.substring(_currentPrefix.length);
      if (rest.isEmpty) continue;

      final slash = rest.indexOf('/');
      if (slash != -1) {
        final folderName = rest.substring(0, slash);
        final fullPrefix = '$_currentPrefix$folderName/';
        dirs.putIfAbsent(
          fullPrefix,
          () => _ZipDisplayNode(
            name: folderName,
            fullEntryName: fullPrefix,
            isDirectory: true,
            size: 0,
            compressedSize: 0,
          ),
        );
      } else if (!e.isDirectory) {
        files.add(
          _ZipDisplayNode(
            name: rest,
            fullEntryName: name,
            isDirectory: false,
            size: e.size,
            compressedSize: e.compressedSize,
          ),
        );
      }
    }

    final dirList = dirs.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    files.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return [...dirList, ...files];
  }

  Future<void> _extractSelected() async {
    final provider = context.read<FileManagerProvider>();
    final zipBaseName = widget.entry.name.toLowerCase().endsWith('.zip')
        ? widget.entry.name.substring(0, widget.entry.name.length - 4)
        : '${widget.entry.name}_extracted';
    final defaultDest = FileUtils.joinPath(
      provider.activePane.currentPath,
      zipBaseName,
    );
    final controller = TextEditingController(text: defaultDest);

    final dest = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Extract ${_selected.length} item(s)'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: controller,
              decoration: const InputDecoration(
                labelText: 'Destination Folder Path',
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                ActionChip(
                  label: const Text('Current Folder'),
                  onPressed: () =>
                      controller.text = provider.activePane.currentPath,
                ),
                if (provider.isDualPane)
                  ActionChip(
                    label: const Text('Other Pane'),
                    onPressed: () =>
                        controller.text = provider.inactivePane.currentPath,
                  ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Extract'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (dest == null || dest.isEmpty || !mounted) return;

    setState(() => _isLoading = true);
    final res = await PrivilegedFsService.extractZipEntries(
      widget.entry.path,
      _selected.toList(),
      dest,
    );
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (res.ok) {
      setState(() => _selected.clear());
      await provider.reloadBothPanes();
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.ok ? 'Extracted to $dest' : (res.error ?? 'Extraction failed'),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _goUp() {
    if (_currentPrefix.isEmpty) return;
    final trimmed = _currentPrefix.substring(0, _currentPrefix.length - 1);
    final idx = trimmed.lastIndexOf('/');
    setState(() {
      _currentPrefix = idx == -1 ? '' : '${trimmed.substring(0, idx + 1)}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nodes = _visibleNodes();

    return PopScope(
      canPop: _currentPrefix.isEmpty && _selected.isEmpty,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_selected.isNotEmpty) {
          setState(() => _selected.clear());
        } else if (_currentPrefix.isNotEmpty) {
          _goUp();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.entry.name,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                _currentPrefix.isEmpty
                    ? '${_allEntries.length} total entries'
                    : '/$_currentPrefix',
                style: TextStyle(
                  fontSize: 11,
                  color:
                      theme.appBarTheme.foregroundColor?.withOpacity(0.75) ??
                      theme.colorScheme.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
          actions: [
            if (_selected.isNotEmpty)
              TextButton.icon(
                onPressed: _extractSelected,
                icon: const Icon(Icons.unarchive, color: Colors.white),
                label: Text(
                  'Extract (${_selected.length})',
                  style: const TextStyle(color: Colors.white),
                ),
              )
            else
              IconButton(
                icon: const Icon(Icons.unarchive_outlined),
                tooltip: 'Extract All',
                onPressed: () => UnzipDialog.show(context, widget.entry.path),
              ),
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              )
            : ListView.builder(
                itemCount: nodes.length + (_currentPrefix.isNotEmpty ? 1 : 0),
                itemBuilder: (_, idx) {
                  if (_currentPrefix.isNotEmpty && idx == 0) {
                    return ListTile(
                      leading: const Icon(Icons.folder),
                      title: const Text('..'),
                      onTap: _goUp,
                    );
                  }
                  final node = nodes[idx - (_currentPrefix.isNotEmpty ? 1 : 0)];
                  final isSel = _selected.contains(node.fullEntryName);
                  final ext = node.isDirectory
                      ? ''
                      : FileUtils.getFileExtension(node.name);
                  return ListTile(
                    selected: isSel,
                    leading: Icon(
                      node.isDirectory
                          ? Icons.folder
                          : FileUtils.getFileIcon(ext),
                      color: node.isDirectory
                          ? theme.colorScheme.primary
                          : FileUtils.getFileColor(ext),
                    ),
                    title: Text(node.name),
                    subtitle: node.isDirectory
                        ? const Text('Folder')
                        : Text(
                            '${FileUtils.formatFileSize(node.size)} (compressed ${FileUtils.formatFileSize(node.compressedSize)})',
                          ),
                    trailing: Checkbox(
                      value: isSel,
                      onChanged: (_) {
                        setState(() {
                          if (isSel) {
                            _selected.remove(node.fullEntryName);
                          } else {
                            _selected.add(node.fullEntryName);
                          }
                        });
                      },
                    ),
                    onTap: () {
                      if (_selected.isNotEmpty) {
                        setState(() {
                          if (isSel) {
                            _selected.remove(node.fullEntryName);
                          } else {
                            _selected.add(node.fullEntryName);
                          }
                        });
                      } else if (node.isDirectory) {
                        setState(() => _currentPrefix = node.fullEntryName);
                      } else {
                        setState(() => _selected.add(node.fullEntryName));
                      }
                    },
                  );
                },
              ),
      ),
    );
  }
}

class _ZipDisplayNode {
  final String name;
  final String fullEntryName;
  final bool isDirectory;
  final int size;
  final int compressedSize;

  const _ZipDisplayNode({
    required this.name,
    required this.fullEntryName,
    required this.isDirectory,
    required this.size,
    required this.compressedSize,
  });
}
