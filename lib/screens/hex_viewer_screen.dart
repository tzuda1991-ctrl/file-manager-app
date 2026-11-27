import 'package:flutter/material.dart';

import '../models/file_entry.dart';
import '../services/privileged_fs_service.dart';
import '../utils/file_utils.dart';

class HexViewerScreen extends StatefulWidget {
  final FileEntry entry;

  const HexViewerScreen({super.key, required this.entry});

  @override
  State<HexViewerScreen> createState() => _HexViewerScreenState();
}

class _HexViewerScreenState extends State<HexViewerScreen> {
  static const int _pageSize = 2048; // 128 rows * 16 bytes
  int _offset = 0;
  int _totalSize = 0;
  String _bytesHex = '';
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadChunk(0);
  }

  Future<void> _loadChunk(int offset) async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final res = await PrivilegedFsService.readHexChunk(
      widget.entry.path,
      offset: offset,
      length: _pageSize,
    );
    if (!mounted) return;
    if (!res.ok) {
      setState(() {
        _isLoading = false;
        _error = res.error ?? 'Failed to read file bytes';
      });
      return;
    }
    setState(() {
      _isLoading = false;
      _offset = res.offset;
      _totalSize = res.totalSize;
      _bytesHex = res.bytesHex;
    });
  }

  Future<void> _jumpToOffset() async {
    final ctrl = TextEditingController(text: _offset.toRadixString(16));
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Jump to Hex Offset'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Hex Offset (e.g. 1A00)',
            prefixText: '0x',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Go'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (raw == null || raw.isEmpty) return;
    final clean = raw.toLowerCase().startsWith('0x') ? raw.substring(2) : raw;
    final parsed = int.tryParse(clean, radix: 16);
    if (parsed != null && parsed >= 0) {
      _loadChunk(parsed.clamp(0, _totalSize));
    }
  }

  List<_HexRow> _buildRows() {
    final rows = <_HexRow>[];
    final byteCount = _bytesHex.length ~/ 2;
    for (int i = 0; i < byteCount; i += 16) {
      final end = (i + 16).clamp(0, byteCount);
      final hexBuf = StringBuffer();
      final asciiBuf = StringBuffer();
      for (int j = i; j < end; j++) {
        final hexPair = _bytesHex.substring(j * 2, j * 2 + 2).toUpperCase();
        hexBuf.write(hexPair);
        hexBuf.write(j == i + 7 ? '  ' : ' ');
        final val = int.parse(hexPair, radix: 16);
        asciiBuf.write(
          val >= 32 && val <= 126 ? String.fromCharCode(val) : '.',
        );
      }
      final addr = (_offset + i)
          .toRadixString(16)
          .toUpperCase()
          .padLeft(8, '0');
      rows.add(
        _HexRow(
          address: addr,
          hex: hexBuf.toString().padRight(49),
          ascii: asciiBuf.toString(),
        ),
      );
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = _buildRows();
    final canPrev = _offset > 0;
    final canNext = _offset + _pageSize < _totalSize;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Hex: ${widget.entry.name}',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              'Size: ${FileUtils.formatFileSize(_totalSize)} • Offset: 0x${_offset.toRadixString(16).toUpperCase()}',
              style: const TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.my_location),
            tooltip: 'Jump to offset',
            onPressed: _jumpToOffset,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: 680,
                      child: ListView.builder(
                        padding: const EdgeInsets.all(8),
                        itemCount: rows.length,
                        itemBuilder: (_, idx) {
                          final r = rows[idx];
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 1.5),
                            child: RichText(
                              text: TextSpan(
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11.5,
                                  color: theme.colorScheme.onSurface,
                                ),
                                children: [
                                  TextSpan(
                                    text: '${r.address}  ',
                                    style: TextStyle(
                                      color: theme.colorScheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  TextSpan(text: r.hex),
                                  TextSpan(
                                    text: ' |${r.ascii}|',
                                    style: TextStyle(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  color: theme.colorScheme.surfaceContainerHigh,
                  child: SafeArea(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        OutlinedButton.icon(
                          onPressed: canPrev
                              ? () => _loadChunk(
                                  (_offset - _pageSize).clamp(0, _totalSize),
                                )
                              : null,
                          icon: const Icon(Icons.chevron_left),
                          label: const Text('Prev 2KB'),
                        ),
                        Text(
                          '0x${_offset.toRadixString(16).toUpperCase()}',
                          style: theme.textTheme.labelMedium,
                        ),
                        OutlinedButton.icon(
                          onPressed: canNext
                              ? () => _loadChunk(_offset + _pageSize)
                              : null,
                          icon: const Icon(Icons.chevron_right),
                          label: const Text('Next 2KB'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _HexRow {
  final String address;
  final String hex;
  final String ascii;

  const _HexRow({
    required this.address,
    required this.hex,
    required this.ascii,
  });
}
