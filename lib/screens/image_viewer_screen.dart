import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/file_entry.dart';
import '../providers/file_manager_provider.dart';
import '../utils/file_utils.dart';

class ImageViewerScreen extends StatefulWidget {
  final List<FileEntry> images;
  final int initialIndex;

  const ImageViewerScreen({
    super.key,
    required this.images,
    this.initialIndex = 0,
  });

  @override
  State<ImageViewerScreen> createState() => _ImageViewerScreenState();
}

class _ImageViewerScreenState extends State<ImageViewerScreen> {
  late PageController _pageController;
  late int _currentIndex;
  final Map<int, String?> _resolvedPaths = {};
  final Set<int> _loadingIndices = {};

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, widget.images.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
    _resolveAt(_currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _resolveAt(int index) async {
    if (_resolvedPaths.containsKey(index) || _loadingIndices.contains(index)) {
      return;
    }
    _loadingIndices.add(index);
    final entry = widget.images[index];
    final provider = context.read<FileManagerProvider>();
    final path = await provider.getReadablePathForAction(entry);
    if (!mounted) return;
    setState(() {
      _resolvedPaths[index] = path;
      _loadingIndices.remove(index);
    });
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.images[_currentIndex];
    final resolvedPath = _resolvedPaths[_currentIndex];

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              entry.name,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              '${_currentIndex + 1} / ${widget.images.length} • ${FileUtils.formatFileSize(entry.size)}',
              style: const TextStyle(fontSize: 11.5, color: Colors.white70),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.share),
            tooltip: 'Share',
            onPressed: resolvedPath == null
                ? null
                : () => Share.shareXFiles([XFile(resolvedPath)]),
          ),
          IconButton(
            icon: const Icon(Icons.open_in_new),
            tooltip: 'Open external',
            onPressed: resolvedPath == null
                ? null
                : () => OpenFilex.open(resolvedPath),
          ),
        ],
      ),
      body: PageView.builder(
        controller: _pageController,
        itemCount: widget.images.length,
        onPageChanged: (idx) {
          setState(() => _currentIndex = idx);
          _resolveAt(idx);
        },
        itemBuilder: (_, idx) {
          final path = _resolvedPaths[idx];
          if (!_resolvedPaths.containsKey(idx)) {
            _resolveAt(idx);
            return const Center(child: CircularProgressIndicator());
          }
          if (path == null) {
            return const Center(
              child: Text(
                'Could not load image',
                style: TextStyle(color: Colors.white70),
              ),
            );
          }
          return InteractiveViewer(
            minScale: 0.5,
            maxScale: 5.0,
            child: Center(
              child: Image.file(
                File(path),
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Text(
                  'Failed to decode image',
                  style: TextStyle(color: Colors.white70),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
