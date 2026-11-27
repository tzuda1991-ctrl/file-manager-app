import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/file_entry.dart';
import '../services/privileged_fs_service.dart';
import '../utils/file_utils.dart';

enum SortField { name, size, date, type }

enum SortOrder { ascending, descending }

enum ClipboardOperation { copy, move }

class TransferResult {
  final int successCount;
  final int skippedCount;
  final String? errorMessage;

  const TransferResult({
    this.successCount = 0,
    this.skippedCount = 0,
    this.errorMessage,
  });

  bool get hasError => errorMessage != null;
}

class FileManagerProvider extends ChangeNotifier {
  String _homePath = '/storage/emulated/0';
  String _currentPath = '/storage/emulated/0';
  List<FileEntry> _items = [];
  final Set<String> _selectedPaths = {};
  final Map<String, int> _dirItemCounts = {};
  List<FileEntry> _clipboardItems = [];
  ClipboardOperation _clipboardOperation = ClipboardOperation.copy;
  SortField _sortField = SortField.name;
  SortOrder _sortOrder = SortOrder.ascending;
  bool _foldersFirst = true;
  bool _showHiddenFiles = false;
  bool _isLoading = false;
  bool _needsPrivilegedAccess = false;
  AccessSource _currentSource = AccessSource.local;
  ShizukuStatus _shizukuStatus = const ShizukuStatus();
  String? _error;
  final List<String> _navigationHistory = [];

  // Getters
  String get homePath => _homePath;
  String get currentPath => _currentPath;
  List<FileEntry> get items => _items;
  Set<String> get selectedPaths => _selectedPaths;
  List<FileEntry> get clipboardItems => _clipboardItems;
  ClipboardOperation get clipboardOperation => _clipboardOperation;
  SortField get sortField => _sortField;
  SortOrder get sortOrder => _sortOrder;
  bool get foldersFirst => _foldersFirst;
  bool get showHiddenFiles => _showHiddenFiles;
  bool get isLoading => _isLoading;
  bool get needsPrivilegedAccess => _needsPrivilegedAccess;
  AccessSource get currentSource => _currentSource;
  ShizukuStatus get shizukuStatus => _shizukuStatus;
  String? get error => _error;
  bool get hasClipboard => _clipboardItems.isNotEmpty;
  bool get isSelectionMode => _selectedPaths.isNotEmpty;
  int get selectedCount => _selectedPaths.length;
  bool get canGoBack => _currentPath != _homePath && _currentPath != '/';

  List<String> get pathSegments {
    return _currentPath.split('/').where((s) => s.isNotEmpty).toList();
  }

  FileManagerProvider() {
    _init();
  }

  Future<void> _init() async {
    try {
      final dir = await getExternalStorageDirectory();
      if (dir != null) {
        final androidIndex = dir.path.indexOf('/Android/');
        if (androidIndex > 0) {
          final rootPath = dir.path.substring(0, androidIndex);
          if (Directory(rootPath).existsSync()) {
            _homePath = rootPath;
            _currentPath = rootPath;
          }
        }
      }
    } catch (_) {
      _homePath = '/storage/emulated/0';
      _currentPath = '/storage/emulated/0';
    }
    await loadDirectory();
  }

  Future<void> refreshShizukuStatus() async {
    _shizukuStatus = await PrivilegedFsService.getShizukuStatus();
    notifyListeners();
  }

  Future<ShizukuStatus> connectShizuku() async {
    _shizukuStatus = await PrivilegedFsService.connectShizuku();
    notifyListeners();
    if (_shizukuStatus.connected) {
      await loadDirectory();
    }
    return _shizukuStatus;
  }

  Future<bool> requestSafForCurrentOrPath([String? path]) async {
    final target = FileUtils.normalizePath(path ?? _currentPath);
    final granted = await PrivilegedFsService.requestSafTree(target);
    if (granted) {
      await loadDirectory();
    }
    return granted;
  }

  Future<void> loadDirectory() async {
    _isLoading = true;
    _error = null;
    _needsPrivilegedAccess = false;
    _dirItemCounts.clear();
    notifyListeners();

    _shizukuStatus = await PrivilegedFsService.getShizukuStatus();

    // Try fast local dart:io first (unless Shizuku is preferred on restricted paths)
    if (!FileUtils.isRestrictedAndroidPath(_currentPath) ||
        !_shizukuStatus.connected) {
      try {
        final dir = Directory(_currentPath);
        if (dir.existsSync()) {
          final entries = <FileEntry>[];
          await for (final entity in dir.list(followLinks: false)) {
            final name = FileUtils.getFileName(entity.path);
            if (!_showHiddenFiles && name.startsWith('.')) continue;

            final isDir = entity is Directory;
            int size = 0;
            DateTime modified = DateTime(1970);
            try {
              final stat = entity.statSync();
              modified = stat.modified;
              if (!isDir) size = stat.size;
            } catch (_) {}

            entries.add(
              FileEntry(
                path: entity.path,
                name: name,
                isDirectory: isDir,
                size: size,
                modified: modified,
                source: AccessSource.local,
              ),
            );
          }

          _items = _sortItems(entries);
          _currentSource = AccessSource.local;
          _isLoading = false;
          _needsPrivilegedAccess = false;
          _error = null;
          notifyListeners();
          return;
        }
      } on FileSystemException {
        // Fall through to Shizuku / SAF
      } catch (_) {
        // Fall through to Shizuku / SAF
      }
    }

    // Try Shizuku / SAF privileged access
    final priv = await PrivilegedFsService.listDir(
      _currentPath,
      showHidden: _showHiddenFiles,
    );

    if (priv.ok) {
      _items = _sortItems(priv.items);
      _currentSource = priv.source;
      _isLoading = false;
      _needsPrivilegedAccess = false;
      _error = null;
      notifyListeners();
      return;
    }

    // Check if directory simply doesn't exist locally and isn't restricted
    final dirExistsLocally = Directory(_currentPath).existsSync();
    final isRestricted = FileUtils.isRestrictedAndroidPath(_currentPath);

    if (isRestricted || dirExistsLocally) {
      _needsPrivilegedAccess = true;
      _error = priv.error ?? 'Restricted folder requires Shizuku or SAF access';
    } else {
      _error = 'Directory does not exist: $_currentPath';
    }
    _items = [];
    _isLoading = false;
    notifyListeners();
  }

  List<FileEntry> _sortItems(List<FileEntry> items) {
    final dirs = items.where((e) => e.isDirectory).toList();
    final files = items.where((e) => !e.isDirectory).toList();

    int Function(FileEntry, FileEntry) comparator;

    switch (_sortField) {
      case SortField.name:
        comparator = (a, b) {
          final nameA = a.name.toLowerCase();
          final nameB = b.name.toLowerCase();
          return _sortOrder == SortOrder.ascending
              ? nameA.compareTo(nameB)
              : nameB.compareTo(nameA);
        };
        break;
      case SortField.size:
        comparator = (a, b) {
          return _sortOrder == SortOrder.ascending
              ? a.size.compareTo(b.size)
              : b.size.compareTo(a.size);
        };
        break;
      case SortField.date:
        comparator = (a, b) {
          return _sortOrder == SortOrder.ascending
              ? a.modified.compareTo(b.modified)
              : b.modified.compareTo(a.modified);
        };
        break;
      case SortField.type:
        comparator = (a, b) {
          final extA = a.extension.toLowerCase();
          final extB = b.extension.toLowerCase();
          final cmp = _sortOrder == SortOrder.ascending
              ? extA.compareTo(extB)
              : extB.compareTo(extA);
          if (cmp != 0) return cmp;
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        };
        break;
    }

    if (_foldersFirst) {
      dirs.sort(comparator);
      files.sort(comparator);
      return [...dirs, ...files];
    } else {
      final all = [...dirs, ...files];
      all.sort(comparator);
      return all;
    }
  }

  Future<void> navigateTo(String path) async {
    final normalized = FileUtils.normalizePath(path);
    if (normalized == _currentPath) return;
    _navigationHistory.add(_currentPath);
    _currentPath = normalized;
    _selectedPaths.clear();
    await loadDirectory();
  }

  Future<bool> navigateToCustomPath(String rawPath) async {
    final normalized = FileUtils.normalizePath(rawPath);
    if (normalized.isEmpty) {
      _error = 'Path cannot be empty';
      notifyListeners();
      return false;
    }

    final isRestricted = FileUtils.isRestrictedAndroidPath(normalized);
    final localExists = Directory(normalized).existsSync();
    final privIsDir = !localExists
        ? await PrivilegedFsService.isDirectory(normalized)
        : false;

    if (!localExists && !privIsDir && !isRestricted) {
      _error = 'Folder not found: $normalized';
      notifyListeners();
      return false;
    }

    await navigateTo(normalized);
    return true;
  }

  Future<bool> goBack() async {
    if (_selectedPaths.isNotEmpty) {
      clearSelection();
      return false;
    }
    if (!canGoBack) return true;

    if (_navigationHistory.isNotEmpty) {
      _currentPath = _navigationHistory.removeLast();
    } else {
      _currentPath = Directory(_currentPath).parent.path;
    }
    _selectedPaths.clear();
    await loadDirectory();
    return false;
  }

  Future<void> goHome() async {
    _navigationHistory.clear();
    _currentPath = _homePath;
    _selectedPaths.clear();
    await loadDirectory();
  }

  Future<void> navigateToSegment(int segmentIndex) async {
    final segments = pathSegments;
    if (segmentIndex < 0 || segmentIndex >= segments.length) return;
    final path = '/${segments.sublist(0, segmentIndex + 1).join('/')}';
    await navigateTo(path);
  }

  // --- Selection ---

  void toggleSelect(String path) {
    if (_selectedPaths.contains(path)) {
      _selectedPaths.remove(path);
    } else {
      _selectedPaths.add(path);
    }
    notifyListeners();
  }

  void selectAll() {
    _selectedPaths.clear();
    for (final item in _items) {
      _selectedPaths.add(item.path);
    }
    notifyListeners();
  }

  void clearSelection() {
    _selectedPaths.clear();
    notifyListeners();
  }

  // --- Clipboard & Path Transfer ---

  Future<List<FileEntry>> _entriesFromPaths(List<String> paths) async {
    final result = <FileEntry>[];
    for (final raw in paths) {
      final p = FileUtils.normalizePath(raw);
      FileEntry? existing;
      for (final item in _items) {
        if (item.path == p) {
          existing = item;
          break;
        }
      }
      if (existing != null) {
        result.add(existing);
        continue;
      }
      final type = FileSystemEntity.typeSync(p);
      if (type != FileSystemEntityType.notFound &&
          !FileUtils.isRestrictedAndroidPath(p)) {
        result.add(
          FileEntry(
            path: p,
            name: FileUtils.getFileName(p),
            isDirectory: type == FileSystemEntityType.directory,
            size: 0,
            modified: DateTime.now(),
            source: AccessSource.local,
          ),
        );
        continue;
      }
      final privStat = await PrivilegedFsService.statPath(p);
      if (privStat != null) {
        result.add(privStat);
      } else {
        result.add(
          FileEntry(
            path: p,
            name: FileUtils.getFileName(p),
            isDirectory: false,
            size: 0,
            modified: DateTime.now(),
            source: _currentSource,
          ),
        );
      }
    }
    return result;
  }

  Future<void> copyItems(List<String> paths) async {
    _clipboardItems = await _entriesFromPaths(paths);
    _clipboardOperation = ClipboardOperation.copy;
    _selectedPaths.clear();
    notifyListeners();
  }

  Future<void> moveItems(List<String> paths) async {
    _clipboardItems = await _entriesFromPaths(paths);
    _clipboardOperation = ClipboardOperation.move;
    _selectedPaths.clear();
    notifyListeners();
  }

  Future<void> pasteItems() async {
    if (_clipboardItems.isEmpty) return;

    final result = await _transferEntities(
      entities: _clipboardItems,
      destinationDirPath: _currentPath,
      operation: _clipboardOperation,
      createDestination: false,
    );

    if (!result.hasError) {
      _clipboardItems = [];
      await loadDirectory();
    } else {
      _error = result.errorMessage;
      notifyListeners();
    }
  }

  Future<TransferResult> copyOrMoveToPath({
    required List<String> sourcePaths,
    required String destinationPath,
    required ClipboardOperation operation,
    bool createDestination = true,
  }) async {
    final cleanSources = sourcePaths
        .map(FileUtils.normalizePath)
        .where((p) => p.isNotEmpty)
        .toList();

    if (cleanSources.isEmpty) {
      return const TransferResult(
        errorMessage: 'Please enter a valid source path',
      );
    }

    for (final src in cleanSources) {
      final existsLocally =
          FileSystemEntity.typeSync(src) != FileSystemEntityType.notFound;
      final existsPriv = !existsLocally
          ? await PrivilegedFsService.exists(src)
          : true;
      if (!existsLocally && !existsPriv) {
        return TransferResult(errorMessage: 'Source does not exist: $src');
      }
    }

    final entities = await _entriesFromPaths(cleanSources);
    final result = await _transferEntities(
      entities: entities,
      destinationDirPath: destinationPath,
      operation: operation,
      createDestination: createDestination,
    );

    if (!result.hasError) {
      _selectedPaths.clear();
      await loadDirectory();
    }
    return result;
  }

  Future<bool> _existsAny(String path) async {
    if (FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound) {
      return true;
    }
    return await PrivilegedFsService.exists(path);
  }

  Future<String> _resolveConflictAny(String path, bool isDir) async {
    if (!await _existsAny(path)) return path;

    final parent = FileUtils.normalizePath(Directory(path).parent.path);
    final name = FileUtils.getFileName(path);
    final dotIndex = isDir ? -1 : name.lastIndexOf('.');

    final String baseName;
    final String ext;
    if (dotIndex > 0) {
      baseName = name.substring(0, dotIndex);
      ext = name.substring(dotIndex);
    } else {
      baseName = name;
      ext = '';
    }

    int counter = 1;
    String candidate = FileUtils.joinPath(parent, '$baseName ($counter)$ext');
    while (await _existsAny(candidate)) {
      counter++;
      candidate = FileUtils.joinPath(parent, '$baseName ($counter)$ext');
    }
    return candidate;
  }

  Future<TransferResult> _transferEntities({
    required List<FileEntry> entities,
    required String destinationDirPath,
    required ClipboardOperation operation,
    required bool createDestination,
  }) async {
    final destDirNorm = FileUtils.normalizePath(destinationDirPath);
    if (destDirNorm.isEmpty) {
      return const TransferResult(
        errorMessage: 'Destination path cannot be empty',
      );
    }

    _isLoading = true;
    _error = null;
    notifyListeners();

    int successCount = 0;
    int skippedCount = 0;

    try {
      final destIsRestricted = FileUtils.isRestrictedAndroidPath(destDirNorm);
      final destType = FileSystemEntity.typeSync(destDirNorm);

      if (destType == FileSystemEntityType.file) {
        _isLoading = false;
        notifyListeners();
        return TransferResult(
          errorMessage: 'Destination is a file, not a folder: $destDirNorm',
        );
      }

      if (destType == FileSystemEntityType.notFound) {
        final privExists = await PrivilegedFsService.exists(destDirNorm);
        if (privExists) {
          final privIsDir = await PrivilegedFsService.isDirectory(destDirNorm);
          if (!privIsDir) {
            _isLoading = false;
            notifyListeners();
            return TransferResult(
              errorMessage: 'Destination is a file, not a folder: $destDirNorm',
            );
          }
        } else if (createDestination) {
          bool created = false;
          if (!destIsRestricted) {
            try {
              await Directory(destDirNorm).create(recursive: true);
              created = true;
            } catch (_) {}
          }
          if (!created) {
            created = await PrivilegedFsService.mkdirs(destDirNorm);
          }
          if (!created) {
            _isLoading = false;
            notifyListeners();
            return TransferResult(
              errorMessage:
                  'Could not create destination folder (check Shizuku/SAF permission): $destDirNorm',
            );
          }
        } else {
          _isLoading = false;
          notifyListeners();
          return TransferResult(
            errorMessage: 'Destination folder does not exist: $destDirNorm',
          );
        }
      }

      for (final item in entities) {
        final sourceNorm = FileUtils.normalizePath(item.path);
        final name = FileUtils.getFileName(sourceNorm);
        final targetPath = FileUtils.joinPath(destDirNorm, name);

        if (item.isDirectory &&
            (destDirNorm == sourceNorm ||
                destDirNorm.startsWith('$sourceNorm/'))) {
          _isLoading = false;
          notifyListeners();
          return TransferResult(
            successCount: successCount,
            skippedCount: skippedCount,
            errorMessage: 'Cannot copy or move a folder into itself ($name)',
          );
        }

        if (operation == ClipboardOperation.move &&
            FileUtils.normalizePath(item.parentPath) == destDirNorm) {
          skippedCount++;
          continue;
        }

        final resolvedDest = await _resolveConflictAny(
          targetPath,
          item.isDirectory,
        );
        final usePrivileged =
            item.source != AccessSource.local ||
            FileUtils.isRestrictedAndroidPath(sourceNorm) ||
            destIsRestricted;

        bool localDone = false;
        if (!usePrivileged) {
          try {
            if (operation == ClipboardOperation.copy) {
              if (item.isDirectory) {
                await _copyDirectory(
                  Directory(sourceNorm),
                  Directory(resolvedDest),
                );
              } else {
                await File(sourceNorm).copy(resolvedDest);
              }
            } else {
              try {
                if (item.isDirectory) {
                  await Directory(sourceNorm).rename(resolvedDest);
                } else {
                  await File(sourceNorm).rename(resolvedDest);
                }
              } catch (_) {
                if (item.isDirectory) {
                  await _copyDirectory(
                    Directory(sourceNorm),
                    Directory(resolvedDest),
                  );
                  await Directory(sourceNorm).delete(recursive: true);
                } else {
                  await File(sourceNorm).copy(resolvedDest);
                  await File(sourceNorm).delete();
                }
              }
            }
            localDone = true;
          } on FileSystemException {
            localDone = false;
          }
        }

        if (!localDone) {
          final ok = operation == ClipboardOperation.copy
              ? await PrivilegedFsService.copyPath(sourceNorm, resolvedDest)
              : await PrivilegedFsService.movePath(sourceNorm, resolvedDest);
          if (!ok) {
            _isLoading = false;
            notifyListeners();
            return TransferResult(
              successCount: successCount,
              skippedCount: skippedCount,
              errorMessage:
                  'Failed to ${operation == ClipboardOperation.copy ? "copy" : "move"} "$name". Connect Shizuku or grant SAF folder access.',
            );
          }
        }

        successCount++;
      }

      _isLoading = false;
      notifyListeners();
      return TransferResult(
        successCount: successCount,
        skippedCount: skippedCount,
      );
    } catch (e) {
      _isLoading = false;
      notifyListeners();
      return TransferResult(
        successCount: successCount,
        skippedCount: skippedCount,
        errorMessage: 'Operation failed: $e',
      );
    }
  }

  Future<void> _copyDirectory(Directory source, Directory destination) async {
    if (!destination.existsSync()) {
      await destination.create(recursive: true);
    }

    await for (final entity in source.list(
      recursive: false,
      followLinks: false,
    )) {
      final name = FileUtils.getFileName(entity.path);
      final targetChild = FileUtils.joinPath(destination.path, name);
      if (entity is Directory) {
        await _copyDirectory(entity, Directory(targetChild));
      } else if (entity is File) {
        await entity.copy(targetChild);
      }
    }
  }

  Future<void> deleteItems(List<String> paths) async {
    _isLoading = true;
    notifyListeners();

    try {
      for (final path in paths) {
        bool deleted = false;
        if (!FileUtils.isRestrictedAndroidPath(path) &&
            _currentSource == AccessSource.local) {
          try {
            final type = FileSystemEntity.typeSync(path);
            if (type == FileSystemEntityType.directory) {
              await Directory(path).delete(recursive: true);
              deleted = true;
            } else if (type == FileSystemEntityType.file) {
              await File(path).delete();
              deleted = true;
            } else if (type == FileSystemEntityType.link) {
              await Link(path).delete();
              deleted = true;
            }
          } on FileSystemException {
            deleted = false;
          }
        }
        if (!deleted) {
          final ok = await PrivilegedFsService.deletePath(path);
          if (!ok) {
            throw Exception('Could not delete: $path');
          }
        }
      }
      _selectedPaths.clear();
      await loadDirectory();
    } catch (e) {
      _error = 'Delete failed: $e';
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> renameItem(String oldPath, String newName) async {
    try {
      final parentDir = FileUtils.normalizePath(Directory(oldPath).parent.path);
      final newPath = FileUtils.joinPath(parentDir, newName);

      if (await _existsAny(newPath)) {
        _error = 'An item with that name already exists';
        notifyListeners();
        return false;
      }

      bool renamed = false;
      if (!FileUtils.isRestrictedAndroidPath(oldPath) &&
          _currentSource == AccessSource.local) {
        try {
          final type = FileSystemEntity.typeSync(oldPath);
          if (type == FileSystemEntityType.directory) {
            await Directory(oldPath).rename(newPath);
          } else {
            await File(oldPath).rename(newPath);
          }
          renamed = true;
        } on FileSystemException {
          renamed = false;
        }
      }

      if (!renamed) {
        renamed = await PrivilegedFsService.renamePath(oldPath, newName);
      }

      if (!renamed) {
        _error = 'Rename failed (check Shizuku or SAF permission)';
        notifyListeners();
        return false;
      }

      _selectedPaths.clear();
      await loadDirectory();
      return true;
    } catch (e) {
      _error = 'Rename failed: $e';
      notifyListeners();
      return false;
    }
  }

  Future<bool> createNewFolder(String name) async {
    try {
      final path = FileUtils.joinPath(_currentPath, name);
      if (await _existsAny(path)) {
        _error = 'Folder already exists';
        notifyListeners();
        return false;
      }

      bool created = false;
      if (!FileUtils.isRestrictedAndroidPath(path) &&
          _currentSource == AccessSource.local) {
        try {
          await Directory(path).create();
          created = true;
        } on FileSystemException {
          created = false;
        }
      }

      if (!created) {
        created = await PrivilegedFsService.mkdirs(path);
      }

      if (!created) {
        _error = 'Could not create folder (check permissions)';
        notifyListeners();
        return false;
      }

      await loadDirectory();
      return true;
    } catch (e) {
      _error = 'Could not create folder: $e';
      notifyListeners();
      return false;
    }
  }

  Future<String?> getReadablePathForAction(FileEntry entry) async {
    if (entry.source == AccessSource.local &&
        !FileUtils.isRestrictedAndroidPath(entry.path)) {
      return entry.path;
    }
    return await PrivilegedFsService.prepareTempCopy(entry.path);
  }

  // --- Sort ---

  void setSortField(SortField field) {
    if (_sortField == field) {
      _sortOrder = _sortOrder == SortOrder.ascending
          ? SortOrder.descending
          : SortOrder.ascending;
    } else {
      _sortField = field;
      _sortOrder = SortOrder.ascending;
    }
    _items = _sortItems(_items);
    notifyListeners();
  }

  void setSortOrder(SortOrder order) {
    _sortOrder = order;
    _items = _sortItems(_items);
    notifyListeners();
  }

  void setFoldersFirst(bool value) {
    _foldersFirst = value;
    _items = _sortItems(_items);
    notifyListeners();
  }

  void toggleHiddenFiles() {
    _showHiddenFiles = !_showHiddenFiles;
    loadDirectory();
  }

  // --- Helpers ---

  int getDirectoryItemCount(FileEntry entry) {
    if (entry.itemCount != null) return entry.itemCount!;
    if (entry.source != AccessSource.local ||
        FileUtils.isRestrictedAndroidPath(entry.path)) {
      return -1;
    }
    final cached = _dirItemCounts[entry.path];
    if (cached != null) return cached;
    try {
      final count = Directory(entry.path).listSync(followLinks: false).length;
      _dirItemCounts[entry.path] = count;
      return count;
    } catch (_) {
      _dirItemCounts[entry.path] = -1;
      return -1;
    }
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  // --- Search ---

  Future<List<FileEntry>> searchFiles(
    String query, {
    bool recursive = false,
  }) async {
    if (query.isEmpty) return [];

    if (_currentSource != AccessSource.local ||
        FileUtils.isRestrictedAndroidPath(_currentPath)) {
      return await PrivilegedFsService.searchFiles(
        _currentPath,
        query,
        recursive: recursive,
        limit: 300,
      );
    }

    final results = <FileEntry>[];
    try {
      final dir = Directory(_currentPath);
      await for (final entity in dir.list(
        recursive: recursive,
        followLinks: false,
      )) {
        final name = FileUtils.getFileName(entity.path);
        if (name.toLowerCase().contains(query.toLowerCase())) {
          final isDir = entity is Directory;
          int size = 0;
          DateTime mod = DateTime(1970);
          try {
            final st = entity.statSync();
            mod = st.modified;
            if (!isDir) size = st.size;
          } catch (_) {}
          results.add(
            FileEntry(
              path: entity.path,
              name: name,
              isDirectory: isDir,
              size: size,
              modified: mod,
              source: AccessSource.local,
            ),
          );
          if (results.length >= 300) break;
        }
      }
    } catch (_) {}

    return results;
  }
}
