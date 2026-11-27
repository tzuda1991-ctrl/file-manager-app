import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/file_entry.dart';
import '../providers/file_manager_provider.dart';

class TextEditorScreen extends StatefulWidget {
  final FileEntry entry;

  const TextEditorScreen({super.key, required this.entry});

  @override
  State<TextEditorScreen> createState() => _TextEditorScreenState();
}

class _TextEditorScreenState extends State<TextEditorScreen> {
  final _controller = TextEditingController();
  final _findController = TextEditingController();
  final _replaceController = TextEditingController();
  bool _isLoading = true;
  bool _isSaving = false;
  bool _hasChanges = false;
  bool _wordWrap = true;
  bool _showSearchBar = false;
  double _fontSize = 13.5;
  String? _loadError;
  String _originalText = '';

  @override
  void initState() {
    super.initState();
    _loadFile();
  }

  @override
  void dispose() {
    _controller.dispose();
    _findController.dispose();
    _replaceController.dispose();
    super.dispose();
  }

  Future<void> _loadFile() async {
    try {
      final provider = context.read<FileManagerProvider>();
      final text = await provider.readTextContent(widget.entry);
      if (!mounted) return;
      if (text == null) {
        setState(() {
          _isLoading = false;
          _loadError = 'Could not read file content';
        });
        return;
      }
      _originalText = text;
      _controller.text = text;
      _controller.addListener(() {
        final changed = _controller.text != _originalText;
        if (changed != _hasChanges && mounted) {
          setState(() => _hasChanges = changed);
        }
      });
      setState(() => _isLoading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = e.toString();
      });
    }
  }

  Future<bool> _save() async {
    setState(() => _isSaving = true);
    final provider = context.read<FileManagerProvider>();
    final ok = await provider.writeTextContent(
      widget.entry.path,
      _controller.text,
    );
    if (!mounted) return false;
    setState(() => _isSaving = false);

    if (ok) {
      _originalText = _controller.text;
      setState(() => _hasChanges = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('File saved'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return true;
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Failed to save file (check permissions)'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return false;
    }
  }

  void _findNext() {
    final query = _findController.text;
    if (query.isEmpty) return;
    final text = _controller.text;
    final start = _controller.selection.extentOffset.clamp(0, text.length);
    var idx = text.toLowerCase().indexOf(query.toLowerCase(), start);
    if (idx == -1 && start > 0) {
      idx = text.toLowerCase().indexOf(query.toLowerCase(), 0);
    }
    if (idx != -1) {
      _controller.selection = TextSelection(
        baseOffset: idx,
        extentOffset: idx + query.length,
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Text not found'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _replaceAll() {
    final query = _findController.text;
    if (query.isEmpty) return;
    final updated = _controller.text.replaceAll(query, _replaceController.text);
    if (updated != _controller.text) {
      _controller.text = updated;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Replaced all occurrences'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<bool> _confirmDiscard() async {
    if (!_hasChanges) return true;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unsaved Changes'),
        content: Text('Save changes to "${widget.entry.name}" before closing?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'discard'),
            child: const Text('Discard'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'cancel'),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'save'),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result == 'discard') return true;
    if (result == 'save') return await _save();
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lineCount = _controller.text.isEmpty
        ? 0
        : '\n'.allMatches(_controller.text).length + 1;

    return PopScope(
      canPop: !_hasChanges,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (await _confirmDiscard() && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${_hasChanges ? "* " : ""}${widget.entry.name}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                '$lineCount lines • ${_controller.text.length} chars',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.find_replace),
              tooltip: 'Find & Replace',
              onPressed: () => setState(() => _showSearchBar = !_showSearchBar),
            ),
            IconButton(
              icon: _isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save),
              tooltip: 'Save',
              onPressed: _isSaving || _isLoading || _loadError != null
                  ? null
                  : _save,
            ),
            PopupMenuButton<String>(
              onSelected: (val) {
                switch (val) {
                  case 'wrap':
                    setState(() => _wordWrap = !_wordWrap);
                    break;
                  case 'zoom_in':
                    setState(() => _fontSize = (_fontSize + 1.5).clamp(10, 24));
                    break;
                  case 'zoom_out':
                    setState(() => _fontSize = (_fontSize - 1.5).clamp(10, 24));
                    break;
                }
              },
              itemBuilder: (_) => [
                CheckedPopupMenuItem<String>(
                  value: 'wrap',
                  checked: _wordWrap,
                  child: const Text('Word wrap'),
                ),
                const PopupMenuItem(
                  value: 'zoom_in',
                  child: Text('Increase font size'),
                ),
                const PopupMenuItem(
                  value: 'zoom_out',
                  child: Text('Decrease font size'),
                ),
              ],
            ),
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _loadError != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    _loadError!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              )
            : Column(
                children: [
                  if (_showSearchBar)
                    Container(
                      padding: const EdgeInsets.all(10),
                      color: theme.colorScheme.surfaceContainerHigh,
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _findController,
                                  decoration: const InputDecoration(
                                    hintText: 'Find...',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonal(
                                onPressed: _findNext,
                                child: const Text('Find'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _replaceController,
                                  decoration: const InputDecoration(
                                    hintText: 'Replace with...',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonal(
                                onPressed: _replaceAll,
                                child: const Text('All'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: _wordWrap
                          ? TextField(
                              controller: _controller,
                              maxLines: null,
                              expands: true,
                              textAlignVertical: TextAlignVertical.top,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: _fontSize,
                              ),
                              decoration: const InputDecoration(
                                border: InputBorder.none,
                                filled: false,
                              ),
                            )
                          : SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: SizedBox(
                                width: 1400,
                                child: TextField(
                                  controller: _controller,
                                  maxLines: null,
                                  expands: true,
                                  textAlignVertical: TextAlignVertical.top,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: _fontSize,
                                  ),
                                  decoration: const InputDecoration(
                                    border: InputBorder.none,
                                    filled: false,
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
