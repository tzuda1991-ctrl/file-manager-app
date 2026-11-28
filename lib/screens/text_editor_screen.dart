import 'dart:isolate';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';

import '../models/file_entry.dart';
import '../providers/file_manager_provider.dart';
import '../widgets/syntax_text_controller.dart';

class _ParsedTextResult {
  final List<String> lines;
  final int totalChars;
  final int maxLineLength;

  const _ParsedTextResult(this.lines, this.totalChars, this.maxLineLength);
}

_ParsedTextResult _parseTextLines(String text) {
  final lines = text.split('\n');
  int maxLen = 0;
  for (final l in lines) {
    if (l.length > maxLen) maxLen = l.length;
  }
  return _ParsedTextResult(lines, text.length, maxLen);
}

String _joinTextLines(List<String> lines) => lines.join('\n');

// Top-level non-async wrapper so Isolate.run never captures State, BuildContext,
// or an enclosing async method's _AsyncCompleter.
Future<R> _runInBackground<T, R>(R Function(T) fn, T arg) {
  return Isolate.run(() => fn(arg));
}

class TextEditorScreen extends StatefulWidget {
  final FileEntry entry;
  final bool initialEditMode;

  const TextEditorScreen({
    super.key,
    required this.entry,
    this.initialEditMode = false,
  });

  @override
  State<TextEditorScreen> createState() => _TextEditorScreenState();
}

class _TextEditorScreenState extends State<TextEditorScreen> {
  static const int _smallFileMaxLines = 1500;
  static const int _smallFileMaxChars = 100000;
  static const int _sectionWindowRadius = 60;
  static const double _lineHeightFactor = 1.45;
  static const double _editorPadH = 8.0;
  static const double _editorPadV = 8.0;

  static const List<String> _quickSymbols = [
    '→',
    '/',
    '+',
    '-',
    '*',
    '=',
    '<',
    '>',
    '(',
    ')',
    '{',
    '}',
    '[',
    ']',
    '"',
    "'",
    '_',
    '.',
    ',',
    ';',
    ':',
    '#',
  ];

  late final SyntaxTextEditingController _editController;
  final UndoHistoryController _undoController = UndoHistoryController();
  final _findController = TextEditingController();
  final _replaceController = TextEditingController();
  final _viewerScrollController = ScrollController();
  final _gutterScrollController = ScrollController();
  final _editScrollController = ScrollController();
  final _focusNode = FocusNode();

  List<String> _lines = [''];
  int _totalChars = 0;
  int _maxLineLength = 0;
  bool _isLoading = true;
  bool _isSaving = false;
  bool _hasChanges = false;
  bool _wordWrap = true;
  bool _showLineNumbers = true;
  bool _syntaxEnabled = true;
  bool _showSearchBar = false;
  bool _editingMode = false;
  bool _isSectionEdit = false;
  int _sectionStart = 0;
  int _sectionEnd = 0;
  bool _syncingScroll = false;

  double _fontSize = 13.5;
  int _selectedLineIndex = 0;
  int _cursorCol = 1;
  String? _loadError;

  bool get _isSmallFile =>
      _lines.length <= _smallFileMaxLines && _totalChars <= _smallFileMaxChars;

  @override
  void initState() {
    super.initState();
    _editController = SyntaxTextEditingController(
      extension: widget.entry.extension,
      syntaxEnabled: _syntaxEnabled,
    );
    _viewerScrollController.addListener(_onViewerScroll);
    _loadFile();
  }

  @override
  void dispose() {
    _viewerScrollController.removeListener(_onViewerScroll);
    _editController.dispose();
    _undoController.dispose();
    _findController.dispose();
    _replaceController.dispose();
    _viewerScrollController.dispose();
    _gutterScrollController.dispose();
    _editScrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onViewerScroll() {
    if (_wordWrap || _syncingScroll || !_gutterScrollController.hasClients) {
      return;
    }
    _syncingScroll = true;
    final max = _gutterScrollController.position.maxScrollExtent;
    _gutterScrollController.jumpTo(
      _viewerScrollController.offset.clamp(0.0, max),
    );
    _syncingScroll = false;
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

      // Split lines in a background isolate for large files without capturing State
      final parsed = text.length >= 50000
          ? await _runInBackground(_parseTextLines, text)
          : _parseTextLines(text);

      if (!mounted) return;
      _lines = parsed.lines;
      _totalChars = parsed.totalChars;
      _maxLineLength = parsed.maxLineLength;

      _editController.addListener(_onEditControllerChanged);

      setState(() {
        _isLoading = false;
        if (widget.initialEditMode && _isSmallFile) {
          _enterFullEditMode();
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = e.toString();
      });
    }
  }

  void _onEditControllerChanged() {
    if (!_editingMode) return;
    final offset = _editController.selection.baseOffset;
    int lineOffset = 1;
    int col = 1;
    if (offset >= 0 && offset <= _editController.text.length) {
      final before = _editController.text.substring(0, offset);
      final lastNl = before.lastIndexOf('\n');
      lineOffset = '\n'.allMatches(before).length + 1;
      col = lastNl == -1 ? offset + 1 : offset - lastNl;
    }
    final actualLineIdx = (_isSectionEdit ? _sectionStart : 0) + lineOffset - 1;
    if (!_hasChanges ||
        actualLineIdx != _selectedLineIndex ||
        col != _cursorCol) {
      if (mounted) {
        setState(() {
          _hasChanges = true;
          _selectedLineIndex = actualLineIdx.clamp(0, _lines.length - 1);
          _cursorCol = col;
        });
      }
    }
  }

  void _enterFullEditMode() {
    _isSectionEdit = false;
    _sectionStart = 0;
    _sectionEnd = _lines.length;
    _editController.removeListener(_onEditControllerChanged);
    _editController.text = _lines.join('\n');
    _editController.addListener(_onEditControllerChanged);
    _editingMode = true;
  }

  void _openEditAtLine(int lineIndex) {
    final safeIdx = lineIndex.clamp(0, _lines.length - 1);
    if (_isSmallFile) {
      setState(() {
        _enterFullEditMode();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _focusNode.requestFocus();
      });
      return;
    }

    // Large file: edit a fast 120-line section around the selected line
    final start = (safeIdx - _sectionWindowRadius).clamp(0, _lines.length - 1);
    final end = (safeIdx + _sectionWindowRadius).clamp(
      start + 1,
      _lines.length,
    );
    final slice = _lines.sublist(start, end).join('\n');

    _editController.removeListener(_onEditControllerChanged);
    _editController.text = slice;
    _editController.addListener(_onEditControllerChanged);

    setState(() {
      _isSectionEdit = true;
      _sectionStart = start;
      _sectionEnd = end;
      _selectedLineIndex = safeIdx;
      _editingMode = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusNode.requestFocus();
    });
  }

  void _applyEditBufferToLines() {
    if (!_editingMode) return;
    final editedLines = _editController.text.split('\n');
    if (_isSectionEdit) {
      _lines.replaceRange(_sectionStart, _sectionEnd, editedLines);
    } else {
      _lines = editedLines;
    }
    int chars = 0;
    int maxLen = 0;
    for (final l in _lines) {
      chars += l.length + 1;
      if (l.length > maxLen) maxLen = l.length;
    }
    _totalChars = chars;
    _maxLineLength = maxLen;
  }

  void _exitEditMode({bool discardSection = false}) {
    if (!_editingMode) return;
    if (!discardSection) {
      _applyEditBufferToLines();
    }
    setState(() {
      _editingMode = false;
      _isSectionEdit = false;
    });
  }

  Future<bool> _save() async {
    if (_editingMode) {
      _applyEditBufferToLines();
    }
    setState(() => _isSaving = true);
    final provider = context.read<FileManagerProvider>();
    final linesSnapshot = List<String>.of(_lines);
    final fullText = (_lines.length > 2000 || _totalChars > 100000)
        ? await _runInBackground(_joinTextLines, linesSnapshot)
        : _joinTextLines(linesSnapshot);
    final ok = await provider.writeTextContent(widget.entry.path, fullText);
    if (!mounted) return false;
    setState(() => _isSaving = false);

    if (ok) {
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

  void _insertSymbol(String symbol) {
    if (!_editingMode) {
      _openEditAtLine(_selectedLineIndex);
      return;
    }
    final textToInsert = symbol == '→' ? '  ' : symbol;
    final sel = _editController.selection;
    final start = sel.isValid ? sel.start : _editController.text.length;
    final end = sel.isValid ? sel.end : _editController.text.length;
    final updated = _editController.text.replaceRange(start, end, textToInsert);
    _editController.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + textToInsert.length),
    );
    _focusNode.requestFocus();
  }

  void _scrollToLine(int targetLineIdx) {
    final safeIdx = targetLineIdx.clamp(0, _lines.length - 1);
    setState(() {
      _selectedLineIndex = safeIdx;
      _cursorCol = 1;
    });

    if (_editingMode) {
      final localIdx = (safeIdx - (_isSectionEdit ? _sectionStart : 0)).clamp(
        0,
        10000,
      );
      if (_editScrollController.hasClients) {
        final y = localIdx * (_fontSize * _lineHeightFactor);
        _editScrollController.jumpTo(
          y.clamp(0.0, _editScrollController.position.maxScrollExtent),
        );
      }
      return;
    }

    if (!_viewerScrollController.hasClients || _lines.isEmpty) return;
    final maxExtent = _viewerScrollController.position.maxScrollExtent;
    final double targetY;
    if (!_wordWrap) {
      targetY = safeIdx * (_fontSize * _lineHeightFactor);
    } else {
      targetY = (safeIdx / _lines.length) * maxExtent;
    }
    _viewerScrollController.jumpTo(targetY.clamp(0.0, maxExtent));
  }

  void _findNext() {
    final query = _findController.text.trim().toLowerCase();
    if (query.isEmpty) return;

    if (_editingMode) {
      final text = _editController.text;
      final start = _editController.selection.extentOffset.clamp(
        0,
        text.length,
      );
      var idx = text.toLowerCase().indexOf(query, start);
      if (idx == -1 && start > 0) {
        idx = text.toLowerCase().indexOf(query, 0);
      }
      if (idx != -1) {
        _editController.selection = TextSelection(
          baseOffset: idx,
          extentOffset: idx + query.length,
        );
        _focusNode.requestFocus();
        return;
      }
    } else {
      final startLine = (_selectedLineIndex + 1) % _lines.length;
      for (int offset = 0; offset < _lines.length; offset++) {
        final idx = (startLine + offset) % _lines.length;
        if (_lines[idx].toLowerCase().contains(query)) {
          _scrollToLine(idx);
          return;
        }
      }
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Text not found'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _replaceAll() {
    final query = _findController.text;
    if (query.isEmpty) return;

    if (_editingMode) {
      final updated = _editController.text.replaceAll(
        query,
        _replaceController.text,
      );
      if (updated != _editController.text) {
        _editController.text = updated;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Replaced all occurrences in editor'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    int hits = 0;
    final repl = _replaceController.text;
    for (int i = 0; i < _lines.length; i++) {
      if (_lines[i].contains(query)) {
        _lines[i] = _lines[i].replaceAll(query, repl);
        hits++;
      }
    }
    if (hits > 0) {
      setState(() => _hasChanges = true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Updated $hits line(s) — tap Save to write file'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No matches found'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _showGoToLineDialog() async {
    final lineCtrl = TextEditingController();
    final target = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Go to Line'),
        content: TextField(
          controller: lineCtrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Line number (1 - ${_lines.length})',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final n = int.tryParse(lineCtrl.text.trim());
              Navigator.pop(ctx, n);
            },
            child: const Text('Go'),
          ),
        ],
      ),
    );
    lineCtrl.dispose();
    if (target == null || target < 1) return;
    _scrollToLine(target - 1);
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
    final isDark = theme.brightness == Brightness.dark;
    _editController.isDark = isDark;
    _editController.syntaxEnabled = _syntaxEnabled;

    final onAppBar =
        theme.appBarTheme.foregroundColor ?? theme.colorScheme.onSurface;
    final disabledOnAppBar = onAppBar.withOpacity(0.35);

    return PopScope(
      canPop: !_hasChanges && !_editingMode,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (_editingMode && !_isSmallFile) {
          _exitEditMode();
          return;
        }
        if (await _confirmDiscard() && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          actions: [
            IconButton(
              icon: Icon(
                Icons.format_list_numbered,
                color: (_isLoading || _loadError != null)
                    ? disabledOnAppBar
                    : onAppBar,
              ),
              tooltip: 'Go to line',
              onPressed: _isLoading || _loadError != null
                  ? null
                  : _showGoToLineDialog,
            ),
            ValueListenableBuilder<UndoHistoryValue>(
              valueListenable: _undoController,
              builder: (context, undoVal, _) {
                final canUndo = _editingMode && undoVal.canUndo;
                final canRedo = _editingMode && undoVal.canRedo;
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.undo,
                        color: canUndo ? onAppBar : disabledOnAppBar,
                      ),
                      tooltip: 'Undo',
                      onPressed: canUndo ? () => _undoController.undo() : null,
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.redo,
                        color: canRedo ? onAppBar : disabledOnAppBar,
                      ),
                      tooltip: 'Redo',
                      onPressed: canRedo ? () => _undoController.redo() : null,
                    ),
                  ],
                );
              },
            ),
            IconButton(
              icon: _isSaving
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: onAppBar,
                      ),
                    )
                  : Icon(
                      Icons.save,
                      color: (_isLoading || _loadError != null)
                          ? disabledOnAppBar
                          : (_hasChanges ? Colors.amberAccent : onAppBar),
                    ),
              tooltip: 'Save',
              onPressed: _isSaving || _isLoading || _loadError != null
                  ? null
                  : _save,
            ),
            IconButton(
              icon: Icon(
                _editingMode ? Icons.check : Icons.edit,
                color: _editingMode ? Colors.lightGreenAccent : onAppBar,
              ),
              tooltip: _editingMode ? 'Done editing' : 'Edit',
              onPressed: _isLoading || _loadError != null
                  ? null
                  : () {
                      if (_editingMode) {
                        _exitEditMode();
                      } else {
                        _openEditAtLine(_selectedLineIndex);
                      }
                    },
            ),
            PopupMenuButton<String>(
              onSelected: (val) async {
                switch (val) {
                  case 'find':
                    setState(() => _showSearchBar = !_showSearchBar);
                    break;
                  case 'copy_line':
                    if (_selectedLineIndex >= 0 &&
                        _selectedLineIndex < _lines.length) {
                      await Clipboard.setData(
                        ClipboardData(text: _lines[_selectedLineIndex]),
                      );
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Copied line ${_selectedLineIndex + 1}',
                            ),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    }
                    break;
                  case 'wrap':
                    setState(() => _wordWrap = !_wordWrap);
                    break;
                  case 'syntax':
                    setState(() => _syntaxEnabled = !_syntaxEnabled);
                    break;
                  case 'numbers':
                    setState(() => _showLineNumbers = !_showLineNumbers);
                    break;
                  case 'zoom_in':
                    setState(() => _fontSize = (_fontSize + 1.5).clamp(10, 24));
                    break;
                  case 'zoom_out':
                    setState(() => _fontSize = (_fontSize - 1.5).clamp(10, 24));
                    break;
                  case 'open_ext':
                    final provider = context.read<FileManagerProvider>();
                    final p = await provider.getReadablePathForAction(
                      widget.entry,
                    );
                    if (p != null) OpenFilex.open(p);
                    break;
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'find',
                  child: ListTile(
                    leading: Icon(Icons.find_replace),
                    title: Text('Find & Replace'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'copy_line',
                  child: ListTile(
                    leading: Icon(Icons.copy),
                    title: Text('Copy Selected Line'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                CheckedPopupMenuItem<String>(
                  value: 'wrap',
                  checked: _wordWrap,
                  child: const Text('Word wrap'),
                ),
                CheckedPopupMenuItem<String>(
                  value: 'syntax',
                  checked: _syntaxEnabled,
                  child: const Text('Syntax highlighting'),
                ),
                CheckedPopupMenuItem<String>(
                  value: 'numbers',
                  checked: _showLineNumbers,
                  child: const Text('Line numbers'),
                ),
                const PopupMenuItem(
                  value: 'zoom_in',
                  child: Text('Increase font size'),
                ),
                const PopupMenuItem(
                  value: 'zoom_out',
                  child: Text('Decrease font size'),
                ),
                const PopupMenuItem(
                  value: 'open_ext',
                  child: Text('Open with external app'),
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
                  // File tab + line:col + UTF-8 status strip
                  Container(
                    width: double.infinity,
                    color: const Color(0xFF3A3A3A),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${_hasChanges ? "* " : ""}${widget.entry.name}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${_selectedLineIndex + 1}:$_cursorCol / ${_lines.length}  UTF-8',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_editingMode && _isSectionEdit)
                    Container(
                      width: double.infinity,
                      color: theme.colorScheme.primaryContainer,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Editing lines ${_sectionStart + 1}–$_sectionEnd (tap ✓ when done)',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () =>
                                _exitEditMode(discardSection: true),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            child: const Text('Cancel'),
                          ),
                        ],
                      ),
                    ),
                  if (_showSearchBar)
                    Container(
                      padding: const EdgeInsets.all(8),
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
                              const SizedBox(width: 6),
                              FilledButton.tonal(
                                onPressed: _findNext,
                                child: const Text('Find'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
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
                              const SizedBox(width: 6),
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
                    child: _editingMode
                        ? _buildEditorMode(theme, isDark)
                        : _buildVirtualizedViewer(theme, isDark),
                  ),
                  // Bottom Quick Symbol Bar
                  Container(
                    height: 42,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      border: Border(
                        top: BorderSide(color: theme.dividerColor, width: 0.7),
                      ),
                    ),
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemCount: _quickSymbols.length,
                      itemBuilder: (_, idx) {
                        final sym = _quickSymbols[idx];
                        return InkWell(
                          onTap: () => _insertSymbol(sym),
                          child: SizedBox(
                            width: 44,
                            child: Center(
                              child: Text(
                                sym,
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w500,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  double get _gutterWidth {
    if (_lines.length >= 100000) return 62.0;
    if (_lines.length >= 10000) return 56.0;
    if (_lines.length >= 1000) return 48.0;
    return 42.0;
  }

  Widget _buildVirtualizedViewer(ThemeData theme, bool isDark) {
    final codeStyle = TextStyle(
      fontFamily: 'monospace',
      fontSize: _fontSize,
      height: _lineHeightFactor,
      color: isDark ? const Color(0xFFE6EDF3) : const Color(0xFF212121),
    );
    final strutStyle = StrutStyle(
      fontFamily: 'monospace',
      fontSize: _fontSize,
      height: _lineHeightFactor,
      forceStrutHeight: true,
    );
    final gutterColor = isDark
        ? const Color(0xFF1A1A1A)
        : const Color(0xFFF7F7F7);
    final numColor = theme.colorScheme.onSurfaceVariant.withOpacity(0.65);
    final gutterWidth = _gutterWidth;
    final singleLineHeight = _fontSize * _lineHeightFactor;
    final ext = widget.entry.extension;

    if (_wordWrap) {
      return ListView.builder(
        controller: _viewerScrollController,
        padding: const EdgeInsets.symmetric(vertical: _editorPadV),
        itemCount: _lines.length,
        itemBuilder: (context, idx) {
          final line = _lines[idx];
          final isSel = idx == _selectedLineIndex;
          return InkWell(
            onTap: () => setState(() => _selectedLineIndex = idx),
            onDoubleTap: () => _openEditAtLine(idx),
            child: Container(
              color: isSel
                  ? theme.colorScheme.primaryContainer.withOpacity(0.32)
                  : null,
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_showLineNumbers)
                      Container(
                        width: gutterWidth,
                        padding: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          color: gutterColor,
                          border: Border(
                            right: BorderSide(
                              color: theme.dividerColor,
                              width: 0.7,
                            ),
                          ),
                        ),
                        alignment: Alignment.topRight,
                        child: Text(
                          '${idx + 1}',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: _fontSize * 0.85,
                            color: numColor,
                          ),
                          strutStyle: strutStyle,
                        ),
                      ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: _editorPadH,
                        ),
                        child: Text.rich(
                          _syntaxEnabled && line.length <= 4000
                              ? SyntaxHighlighter.highlightText(
                                  line.isEmpty ? ' ' : line,
                                  extension: ext,
                                  isDark: isDark,
                                  baseStyle: codeStyle,
                                )
                              : TextSpan(
                                  text: line.isEmpty ? ' ' : line,
                                  style: codeStyle,
                                ),
                          strutStyle: strutStyle,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }

    // Unwrapped horizontal scroll mode: fixed itemExtent = 0px drift
    final contentWidth = (_maxLineLength * (_fontSize * 0.65) + 48).clamp(
      MediaQuery.of(context).size.width,
      8000.0,
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_showLineNumbers)
          Container(
            width: gutterWidth,
            decoration: BoxDecoration(
              color: gutterColor,
              border: Border(
                right: BorderSide(color: theme.dividerColor, width: 0.7),
              ),
            ),
            child: ListView.builder(
              controller: _gutterScrollController,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(vertical: _editorPadV),
              itemExtent: singleLineHeight,
              itemCount: _lines.length,
              itemBuilder: (_, idx) {
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      '${idx + 1}',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: _fontSize * 0.85,
                        color: numColor,
                      ),
                      strutStyle: strutStyle,
                    ),
                  ),
                );
              },
            ),
          ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: contentWidth,
              child: ListView.builder(
                controller: _viewerScrollController,
                padding: const EdgeInsets.symmetric(vertical: _editorPadV),
                itemExtent: singleLineHeight,
                itemCount: _lines.length,
                itemBuilder: (_, idx) {
                  final line = _lines[idx];
                  final isSel = idx == _selectedLineIndex;
                  return InkWell(
                    onTap: () => setState(() => _selectedLineIndex = idx),
                    onDoubleTap: () => _openEditAtLine(idx),
                    child: Container(
                      color: isSel
                          ? theme.colorScheme.primaryContainer.withOpacity(0.32)
                          : null,
                      padding: const EdgeInsets.symmetric(
                        horizontal: _editorPadH,
                      ),
                      alignment: Alignment.centerLeft,
                      child: Text.rich(
                        _syntaxEnabled && line.length <= 4000
                            ? SyntaxHighlighter.highlightText(
                                line.isEmpty ? ' ' : line,
                                extension: ext,
                                isDark: isDark,
                                baseStyle: codeStyle,
                              )
                            : TextSpan(
                                text: line.isEmpty ? ' ' : line,
                                style: codeStyle,
                              ),
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.clip,
                        strutStyle: strutStyle,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEditorMode(ThemeData theme, bool isDark) {
    final codeStyle = TextStyle(
      fontFamily: 'monospace',
      fontSize: _fontSize,
      height: _lineHeightFactor,
      color: isDark ? const Color(0xFFE6EDF3) : const Color(0xFF212121),
    );
    final strutStyle = StrutStyle(
      fontFamily: 'monospace',
      fontSize: _fontSize,
      height: _lineHeightFactor,
      forceStrutHeight: true,
    );

    final textField = TextField(
      controller: _editController,
      undoController: _undoController,
      focusNode: _focusNode,
      scrollController: _editScrollController,
      maxLines: null,
      expands: true,
      textAlignVertical: TextAlignVertical.top,
      style: codeStyle,
      strutStyle: strutStyle,
      decoration: const InputDecoration(
        border: InputBorder.none,
        filled: false,
        contentPadding: EdgeInsets.symmetric(
          horizontal: _editorPadH,
          vertical: _editorPadV,
        ),
        isCollapsed: true,
      ),
    );

    if (!_showLineNumbers) {
      return _wordWrap
          ? textField
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(width: 2400, child: textField),
            );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final gutterWidth = _gutterWidth;
        final editorWidth =
            (constraints.maxWidth - gutterWidth - (_editorPadH * 2) - 3.0)
                .clamp(120.0, 2400.0);

        final editLines = _editController.text.split('\n');
        final starts = _computeStartsForEditBuffer(
          editLines,
          codeStyle,
          strutStyle,
          editorWidth,
        );
        final singleLineHeight = _fontSize * _lineHeightFactor;
        final gutterColor = isDark
            ? const Color(0xFF1A1A1A)
            : const Color(0xFFF7F7F7);
        final numColor = theme.colorScheme.onSurfaceVariant.withOpacity(0.65);

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: gutterWidth,
              decoration: BoxDecoration(
                color: gutterColor,
                border: Border(
                  right: BorderSide(color: theme.dividerColor, width: 0.7),
                ),
              ),
              child: AnimatedBuilder(
                animation: _editScrollController,
                builder: (_, __) {
                  final scrollOffset = _editScrollController.hasClients
                      ? _editScrollController.offset
                      : 0.0;
                  return ClipRect(
                    child: CustomPaint(
                      painter: _EditLineNumberPainter(
                        visualStartRows: starts,
                        lineCount: editLines.length,
                        startLineNumber:
                            (_isSectionEdit ? _sectionStart : 0) + 1,
                        scrollOffset: scrollOffset,
                        topPadding: _editorPadV,
                        rowHeight: singleLineHeight,
                        fontSize: _fontSize * 0.85,
                        textColor: numColor,
                      ),
                    ),
                  );
                },
              ),
            ),
            Expanded(
              child: _wordWrap
                  ? textField
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(width: 2400, child: textField),
                    ),
            ),
          ],
        );
      },
    );
  }

  List<int> _computeStartsForEditBuffer(
    List<String> lines,
    TextStyle style,
    StrutStyle strutStyle,
    double maxWidth,
  ) {
    final starts = List<int>.filled(lines.length + 1, 0);
    if (!_wordWrap) {
      for (int i = 0; i < lines.length; i++) {
        starts[i + 1] = i + 1;
      }
      return starts;
    }

    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      strutStyle: strutStyle,
    );
    final safeChars = (maxWidth / (_fontSize * 0.66)).floor() - 1;
    int running = 0;
    for (int i = 0; i < lines.length; i++) {
      final l = lines[i];
      int rows = 1;
      if (l.isNotEmpty && l.length > safeChars) {
        painter.text = TextSpan(text: l, style: style);
        painter.layout(maxWidth: maxWidth);
        final m = painter.computeLineMetrics();
        if (m.length > 1) rows = m.length;
      }
      running += rows;
      starts[i + 1] = running;
    }
    return starts;
  }
}

class _EditLineNumberPainter extends CustomPainter {
  final List<int> visualStartRows;
  final int lineCount;
  final int startLineNumber;
  final double scrollOffset;
  final double topPadding;
  final double rowHeight;
  final double fontSize;
  final Color textColor;

  const _EditLineNumberPainter({
    required this.visualStartRows,
    required this.lineCount,
    required this.startLineNumber,
    required this.scrollOffset,
    required this.topPadding,
    required this.rowHeight,
    required this.fontSize,
    required this.textColor,
  });

  int _findFirstLineAtRow(int targetRow) {
    int lo = 0;
    int hi = lineCount - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (visualStartRows[mid] <= targetRow) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (lineCount <= 0 || rowHeight <= 0) return;
    final firstRow = ((scrollOffset - topPadding) / rowHeight).floor().clamp(
      0,
      visualStartRows[lineCount],
    );
    final lastRow = ((scrollOffset + size.height - topPadding) / rowHeight)
        .ceil();

    int idx = _findFirstLineAtRow(firstRow);
    final painter = TextPainter(textDirection: TextDirection.ltr);
    final style = TextStyle(
      fontFamily: 'monospace',
      fontSize: fontSize,
      color: textColor,
    );

    while (idx < lineCount && visualStartRows[idx] <= lastRow) {
      final y = topPadding + visualStartRows[idx] * rowHeight - scrollOffset;
      painter.text = TextSpan(text: '${startLineNumber + idx}', style: style);
      painter.layout();
      final dy = y + ((rowHeight - painter.height) / 2);
      painter.paint(canvas, Offset(size.width - painter.width - 6, dy));
      idx++;
    }
  }

  @override
  bool shouldRepaint(covariant _EditLineNumberPainter oldDelegate) {
    return oldDelegate.scrollOffset != scrollOffset ||
        oldDelegate.visualStartRows != visualStartRows ||
        oldDelegate.lineCount != lineCount ||
        oldDelegate.startLineNumber != startLineNumber ||
        oldDelegate.rowHeight != rowHeight ||
        oldDelegate.fontSize != fontSize ||
        oldDelegate.textColor != textColor;
  }
}
