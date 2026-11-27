import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';

import '../models/file_entry.dart';
import '../providers/file_manager_provider.dart';
import '../widgets/syntax_text_controller.dart';

class TextEditorScreen extends StatefulWidget {
  final FileEntry entry;

  const TextEditorScreen({super.key, required this.entry});

  @override
  State<TextEditorScreen> createState() => _TextEditorScreenState();
}

class _TextEditorScreenState extends State<TextEditorScreen> {
  late final SyntaxTextEditingController _controller;
  final UndoHistoryController _undoController = UndoHistoryController();
  final _findController = TextEditingController();
  final _replaceController = TextEditingController();
  final _editorScrollController = ScrollController();
  final _focusNode = FocusNode();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _hasChanges = false;
  bool _wordWrap = true;
  bool _showLineNumbers = true;
  bool _syntaxEnabled = true;
  bool _readOnly = false;
  bool _showSearchBar = false;
  double _fontSize = 13.5;
  int _cursorLine = 1;
  int _cursorCol = 1;
  String? _loadError;
  String _originalText = '';

  // Cached line wrapping data for zero-lag scrolling & cursor moves
  String? _cachedWrapText;
  bool? _cachedWordWrap;
  double? _cachedWrapWidth;
  double? _cachedWrapFontSize;
  double? _cachedTextScale;
  List<String> _cachedLines = const [''];
  List<int> _cachedVisualStartRows = const [0, 1];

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

  @override
  void initState() {
    super.initState();
    _controller = SyntaxTextEditingController(
      extension: widget.entry.extension,
      syntaxEnabled: _syntaxEnabled,
    );
    _loadFile();
  }

  @override
  void dispose() {
    _controller.dispose();
    _undoController.dispose();
    _findController.dispose();
    _replaceController.dispose();
    _editorScrollController.dispose();
    _focusNode.dispose();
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
      _controller.addListener(_onControllerChanged);
      setState(() => _isLoading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = e.toString();
      });
    }
  }

  void _onControllerChanged() {
    final changed = _controller.text != _originalText;
    final offset = _controller.selection.baseOffset;
    int line = 1;
    int col = 1;
    if (offset >= 0 && offset <= _controller.text.length) {
      final before = _controller.text.substring(0, offset);
      final lastNl = before.lastIndexOf('\n');
      line = '\n'.allMatches(before).length + 1;
      col = lastNl == -1 ? offset + 1 : offset - lastNl;
    }
    if (changed != _hasChanges || line != _cursorLine || col != _cursorCol) {
      if (mounted) {
        setState(() {
          _hasChanges = changed;
          _cursorLine = line;
          _cursorCol = col;
        });
      }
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

  void _insertSymbol(String symbol) {
    if (_readOnly) {
      setState(() => _readOnly = false);
    }
    final textToInsert = symbol == '→' ? '  ' : symbol;
    final sel = _controller.selection;
    final start = sel.isValid ? sel.start : _controller.text.length;
    final end = sel.isValid ? sel.end : _controller.text.length;
    final updated = _controller.text.replaceRange(start, end, textToInsert);
    _controller.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + textToInsert.length),
    );
    _focusNode.requestFocus();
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
      _focusNode.requestFocus();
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

  Future<void> _showGoToLineDialog() async {
    final lineCtrl = TextEditingController();
    final lines = _controller.text.split('\n');
    final target = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Go to Line'),
        content: TextField(
          controller: lineCtrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Line number (1 - ${lines.length})',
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
    final clampedLine = target.clamp(1, lines.length);
    int offset = 0;
    for (int i = 0; i < clampedLine - 1; i++) {
      offset += lines[i].length + 1;
    }
    _controller.selection = TextSelection.collapsed(offset: offset);
    _focusNode.requestFocus();
    if (_editorScrollController.hasClients) {
      final visualRow = (clampedLine - 1 < _cachedVisualStartRows.length)
          ? _cachedVisualStartRows[clampedLine - 1]
          : clampedLine - 1;
      final approxY = visualRow * (_fontSize * _lineHeightFactor);
      _editorScrollController.animateTo(
        approxY.clamp(0.0, _editorScrollController.position.maxScrollExtent),
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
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
    final isDark = theme.brightness == Brightness.dark;
    _controller.isDark = isDark;
    _controller.syntaxEnabled = _syntaxEnabled;

    final onAppBar =
        theme.appBarTheme.foregroundColor ?? theme.colorScheme.onSurface;
    final disabledOnAppBar = onAppBar.withOpacity(0.35);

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
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.undo,
                        color: undoVal.canUndo ? onAppBar : disabledOnAppBar,
                      ),
                      tooltip: 'Undo',
                      onPressed: undoVal.canUndo
                          ? () => _undoController.undo()
                          : null,
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.redo,
                        color: undoVal.canRedo ? onAppBar : disabledOnAppBar,
                      ),
                      tooltip: 'Redo',
                      onPressed: undoVal.canRedo
                          ? () => _undoController.redo()
                          : null,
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
                _readOnly ? Icons.lock_outline : Icons.edit,
                color: onAppBar,
              ),
              tooltip: _readOnly ? 'Tap to unlock editing' : 'Lock read-only',
              onPressed: () {
                setState(() => _readOnly = !_readOnly);
                if (!_readOnly) _focusNode.requestFocus();
              },
            ),
            PopupMenuButton<String>(
              onSelected: (val) async {
                switch (val) {
                  case 'find':
                    setState(() => _showSearchBar = !_showSearchBar);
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
                  // File tab + line:col + UTF-8 status strip (MT-style)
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
                          '$_cursorLine:$_cursorCol  UTF-8${_readOnly ? "  LOCK" : ""}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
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
                  Expanded(child: _buildEditorBody(theme, isDark)),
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

  Widget _buildEditorBody(ThemeData theme, bool isDark) {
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
      controller: _controller,
      undoController: _undoController,
      focusNode: _focusNode,
      scrollController: _editorScrollController,
      readOnly: _readOnly,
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
        const gutterWidth = 48.0;
        final editorWidth =
            (constraints.maxWidth - gutterWidth - (_editorPadH * 2) - 3.0)
                .clamp(120.0, 2400.0);

        _ensureWrapCache(
          text: _controller.text,
          style: codeStyle,
          strutStyle: strutStyle,
          maxWidth: editorWidth,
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
                animation: _editorScrollController,
                builder: (_, __) {
                  final scrollOffset = _editorScrollController.hasClients
                      ? _editorScrollController.offset
                      : 0.0;
                  return ClipRect(
                    child: CustomPaint(
                      painter: _LineNumberPainter(
                        visualStartRows: _cachedVisualStartRows,
                        lineCount: _cachedLines.length,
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

  void _ensureWrapCache({
    required String text,
    required TextStyle style,
    required StrutStyle strutStyle,
    required double maxWidth,
  }) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    if (_cachedWrapText == text &&
        _cachedWordWrap == _wordWrap &&
        _cachedWrapWidth == maxWidth &&
        _cachedWrapFontSize == _fontSize &&
        _cachedTextScale == textScale) {
      return;
    }

    final lines = text.split('\n');
    final starts = List<int>.filled(lines.length + 1, 0);

    if (!_wordWrap || lines.length > 25000) {
      for (int i = 0; i < lines.length; i++) {
        starts[i + 1] = i + 1;
      }
    } else {
      final painter = TextPainter(
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
        strutStyle: strutStyle,
      );
      // Fast monospace width pre-filter avoids TextPainter layout on short lines
      final safeChars = (maxWidth / (_fontSize * 0.66)).floor() - 1;
      int running = 0;
      for (int i = 0; i < lines.length; i++) {
        final l = lines[i];
        int visualRows = 1;
        if (l.isNotEmpty && l.length > safeChars) {
          painter.text = TextSpan(text: l, style: style);
          painter.layout(maxWidth: maxWidth);
          final metrics = painter.computeLineMetrics();
          if (metrics.length > 1) {
            visualRows = metrics.length;
          }
        }
        running += visualRows;
        starts[i + 1] = running;
      }
    }

    _cachedWrapText = text;
    _cachedWordWrap = _wordWrap;
    _cachedWrapWidth = maxWidth;
    _cachedWrapFontSize = _fontSize;
    _cachedTextScale = textScale;
    _cachedLines = lines;
    _cachedVisualStartRows = starts;
  }
}

class _LineNumberPainter extends CustomPainter {
  final List<int> visualStartRows;
  final int lineCount;
  final double scrollOffset;
  final double topPadding;
  final double rowHeight;
  final double fontSize;
  final Color textColor;

  const _LineNumberPainter({
    required this.visualStartRows,
    required this.lineCount,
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

    int lineIdx = _findFirstLineAtRow(firstRow);
    final painter = TextPainter(textDirection: TextDirection.ltr);
    final style = TextStyle(
      fontFamily: 'monospace',
      fontSize: fontSize,
      color: textColor,
    );

    while (lineIdx < lineCount && visualStartRows[lineIdx] <= lastRow) {
      final y =
          topPadding + visualStartRows[lineIdx] * rowHeight - scrollOffset;
      painter.text = TextSpan(text: '${lineIdx + 1}', style: style);
      painter.layout();
      final dy = y + ((rowHeight - painter.height) / 2);
      painter.paint(canvas, Offset(size.width - painter.width - 6, dy));
      lineIdx++;
    }
  }

  @override
  bool shouldRepaint(covariant _LineNumberPainter oldDelegate) {
    return oldDelegate.scrollOffset != scrollOffset ||
        oldDelegate.visualStartRows != visualStartRows ||
        oldDelegate.lineCount != lineCount ||
        oldDelegate.rowHeight != rowHeight ||
        oldDelegate.fontSize != fontSize ||
        oldDelegate.textColor != textColor;
  }
}
