import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/file_manager_provider.dart';
import '../utils/file_utils.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _searchController = TextEditingController();
  final _focusNode = FocusNode();
  List<FileSystemEntity> _results = [];
  bool _isSearching = false;
  bool _recursive = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _focusNode.requestFocus();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _focusNode.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      _performSearch(query);
    });
  }

  Future<void> _performSearch(String query) async {
    if (query.trim().isEmpty) {
      setState(() {
        _results = [];
        _isSearching = false;
      });
      return;
    }

    setState(() => _isSearching = true);

    final provider = context.read<FileManagerProvider>();
    final results = await provider.searchFiles(
      query.trim(),
      recursive: _recursive,
    );

    if (mounted) {
      setState(() {
        _results = results;
        _isSearching = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FileManagerProvider>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _searchController,
          focusNode: _focusNode,
          decoration: InputDecoration(
            hintText: 'Search in ${provider.currentPath.split("/").last}...',
            border: InputBorder.none,
            filled: false,
          ),
          onChanged: _onSearchChanged,
          style: theme.textTheme.bodyLarge,
        ),
        actions: [
          if (_searchController.text.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.clear),
              onPressed: () {
                _searchController.clear();
                setState(() {
                  _results = [];
                  _isSearching = false;
                });
              },
            ),
        ],
      ),
      body: Column(
        children: [
          // Options bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                FilterChip(
                  label: const Text('Search subfolders'),
                  selected: _recursive,
                  onSelected: (value) {
                    setState(() => _recursive = value);
                    _performSearch(_searchController.text);
                  },
                  avatar: Icon(
                    _recursive ? Icons.folder_copy : Icons.folder,
                    size: 18,
                  ),
                ),
                const Spacer(),
                if (_results.isNotEmpty)
                  Text(
                    '${_results.length} result${_results.length == 1 ? '' : 's'}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          // Results
          Expanded(
            child: _buildBody(theme, provider),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(ThemeData theme, FileManagerProvider provider) {
    if (_isSearching) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_searchController.text.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.search,
              size: 64,
              color: theme.colorScheme.onSurfaceVariant.withOpacity(0.3),
            ),
            const SizedBox(height: 16),
            Text(
              'Start typing to search',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant.withOpacity(0.6),
              ),
            ),
          ],
        ),
      );
    }

    if (_results.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.search_off,
              size: 64,
              color: theme.colorScheme.onSurfaceVariant.withOpacity(0.3),
            ),
            const SizedBox(height: 16),
            Text(
              'No results found',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant.withOpacity(0.6),
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      itemCount: _results.length,
      itemBuilder: (context, index) {
        final entity = _results[index];
        final name = entity.path.split(Platform.pathSeparator).last;
        final isDir = entity is Directory;
        final ext = FileUtils.getFileExtension(entity.path);
        final parentPath = entity.parent.path;

        return ListTile(
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: isDir
                  ? theme.colorScheme.primaryContainer
                  : FileUtils.getFileColor(ext).withOpacity(0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              isDir ? Icons.folder_rounded : FileUtils.getFileIcon(ext),
              color: isDir
                  ? theme.colorScheme.primary
                  : FileUtils.getFileColor(ext),
              size: 22,
            ),
          ),
          title: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            _shortenPath(parentPath, provider.currentPath),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () {
            // Navigate to the parent directory of the result
            provider.navigateTo(parentPath);
            Navigator.pop(context);
          },
        );
      },
    );
  }

  String _shortenPath(String path, String basePath) {
    if (path.startsWith(basePath)) {
      final relative = path.substring(basePath.length);
      if (relative.isEmpty) return './';
      return '.${relative}';
    }
    return path;
  }
}
