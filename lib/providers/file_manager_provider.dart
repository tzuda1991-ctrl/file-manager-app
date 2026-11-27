import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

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
  List<FileSystemEntity> _items = [];
  final Set<String> _selectedPaths = {};
  final Map<String, int> _dirItemCounts = {};
  List<FileSystemEntity> _clipboardItems = [];
  ClipboardOperation _clipboardOperation = ClipboardOperation.copy;
  SortField _sortField = SortField.name;
  SortOrder _sortOrder = SortOrder.ascending;
  bool _foldersFirst = true;
  bool _showHiddenFiles = false;
  bool _isLoading = false;
  String? _error;
  final List<String> _navigationHistory = [];

  // Getters
  String get homePath => _homePath;
  String get currentPath => _currentPath;
  List<FileSystemEntity> get items => _items;
  Set<String> get selectedPaths => _selectedPaths;
  List<FileSystemEntity> get clipboardItems => _clipboardItems;
  ClipboardOperation get clipboardOperation => _clipboardOperation;
  SortField get sortField => _sortField;
  SortOrder get sortOrder => _sortOrder;
  bool get foldersFirst => _foldersFirst;
  bool get showHiddenFiles => _showHiddenFiles;
  bool get isLoading => _isLoading;
  String? get error => _error;
  bool get hasClipboard => _clipboardItems.isNotEmpty;
  bool get isSelectionMode => _selectedPaths.isNotEmpty;
  int get selectedCount => _selectedPaths.length;
  bool get canGoBack => _currentPath != _homePath && _currentPath != '/';

  List<String> get pathSegments {
    final segments = _currentPath
        .split('/')
        .where((s) => s.isNotEmpty)
        .toList();
    return segments;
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

  Future<void> loadDirectory() async {
    _isLoading = true;
    _error = null;
    _dirItemCounts.clear();
    notifyListeners();

    try {
      final dir = Directory(_currentPath);
      if (!dir.existsSync()) {
        _error = 'Directory does not exist: $_currentPath';
        _items = [];
        _isLoading = false;
        notifyListeners();
        return;
      }

      final allEntities = <FileSystemEntity>[];
      await for (final entity in dir.list(followLinks: false)) {
        allEntities.add(entity);
      }

      final List<FileSystemEntity> filtered;
      if (_showHiddenFiles) {
        filtered = allEntities;
      } else {
        filtered = allEntities.where((entity) {
          final name = FileUtils.getFileName(entity.path);
          return !name.startsWith('.');
        }).toList();
      }

      _items = _sortItems(filtered);
      _isLoading = false;
      _error = null;
      notifyListeners();
    } catch (e) {
      _error = 'Could not access directory: $e';
      _items = [];
      _isLoading = false;
      notifyListeners();
    }
  }

  List<FileSystemEntity> _sortItems(List<FileSystemEntity> items) {
    final dirs = items.whereType<Directory>().toList().cast<FileSystemEntity>();
    final files = items.where((e) => e is File || e is Link).toList();

    int Function(FileSystemEntity, FileSystemEntity) comparator;

    switch (_sortField) {
      case SortField.name:
        comparator = (a, b) {
          final nameA = FileUtils.getFileName(a.path).toLowerCase();
          final nameB = FileUtils.getFileName(b.path).toLowerCase();
          return _sortOrder == SortOrder.ascending
              ? nameA.compareTo(nameB)
              : nameB.compareTo(nameA);
        };
        break;
      case SortField.size:
        comparator = (a, b) {
          final sizeA = _getEntitySize(a);
          final sizeB = _getEntitySize(b);
          return _sortOrder == SortOrder.ascending
              ? sizeA.compareTo(sizeB)
              : sizeB.compareTo(sizeA);
        };
        break;
      case SortField.date:
        comparator = (a, b) {
          final dateA = _getEntityDate(a);
          final dateB = _getEntityDate(b);
          return _sortOrder == SortOrder.ascending
              ? dateA.compareTo(dateB)
              : dateB.compareTo(dateA);
        };
        break;
      case SortField.type:
        comparator = (a, b) {
          final extA = FileUtils.getFileExtension(a.path).toLowerCase();
          final extB = FileUtils.getFileExtension(b.path).toLowerCase();
          final cmp = _sortOrder == SortOrder.ascending
              ? extA.compareTo(extB)
              : extB.compareTo(extA);
          if (cmp != 0) return cmp;
          final nameA = FileUtils.getFileName(a.path).toLowerCase();
          final nameB = FileUtils.getFileName(b.path).toLowerCase();
          return nameA.compareTo(nameB);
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

  int _getEntitySize(FileSystemEntity entity) {
    try {
      if (entity is File) return entity.lengthSync();
    } catch (_) {}
    return 0;
  }

  DateTime _getEntityDate(FileSystemEntity entity) {
    try {
      return entity.statSync().modified;
    } catch (_) {
      return DateTime(1970);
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

    final dir = Directory(normalized);
    if (!dir.existsSync()) {
      _error = 'Folder not found: $normalized';
      notifyListeners();
      return false;
    }

    await navigateTo(normalized);
    return _error == null;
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

  void copyItems(List<String> paths) {
    _clipboardItems = _entitiesFromPaths(paths);
    _clipboardOperation = ClipboardOperation.copy;
    _selectedPaths.clear();
    notifyListeners();
  }

  void moveItems(List<String> paths) {
    _clipboardItems = _entitiesFromPaths(paths);
    _clipboardOperation = ClipboardOperation.move;
    _selectedPaths.clear();
    notifyListeners();
  }

  List<FileSystemEntity> _entitiesFromPaths(List<String> paths) {
    return paths.map((p) {
      final normalized = FileUtils.normalizePath(p);
      if (FileSystemEntity.isDirectorySync(normalized)) {
        return Directory(normalized);
      }
      return File(normalized);
    }).toList();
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
      if (FileSystemEntity.typeSync(src) == FileSystemEntityType.notFound) {
        return TransferResult(errorMessage: 'Source does not exist: $src');
      }
    }

    final entities = _entitiesFromPaths(cleanSources);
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

  Future<TransferResult> _transferEntities({
    required List<FileSystemEntity> entities,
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
      final destDir = Directory(destDirNorm);
      final destType = FileSystemEntity.typeSync(destDirNorm);

      if (destType == FileSystemEntityType.file) {
        _isLoading = false;
        notifyListeners();
        return TransferResult(
          errorMessage: 'Destination is a file, not a folder: $destDirNorm',
        );
      }

      if (destType == FileSystemEntityType.notFound) {
        if (createDestination) {
          await destDir.create(recursive: true);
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

        if (item is Directory) {
          if (destDirNorm == sourceNorm ||
              destDirNorm.startsWith('$sourceNorm/')) {
            _isLoading = false;
            notifyListeners();
            return TransferResult(
              successCount: successCount,
              skippedCount: skippedCount,
              errorMessage: 'Cannot copy or move a folder into itself ($name)',
            );
          }
        }

        if (operation == ClipboardOperation.move &&
            FileUtils.normalizePath(item.parent.path) == destDirNorm) {
          skippedCount++;
          continue;
        }

        final resolvedDest = _resolveConflict(targetPath);

        if (operation == ClipboardOperation.copy) {
          if (item is Directory) {
            await _copyDirectory(item, Directory(resolvedDest));
          } else if (item is File) {
            await item.copy(resolvedDest);
          }
        } else {
          try {
            await item.rename(resolvedDest);
          } catch (_) {
            if (item is Directory) {
              await _copyDirectory(item, Directory(resolvedDest));
              await item.delete(recursive: true);
            } else if (item is File) {
              await item.copy(resolvedDest);
              await item.delete();
            }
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

  String _resolveConflict(String path) {
    if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
      return path;
    }

    final parent = FileUtils.normalizePath(Directory(path).parent.path);
    final name = FileUtils.getFileName(path);
    final isDir = FileSystemEntity.isDirectorySync(path);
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
    String newPath = FileUtils.joinPath(parent, '$baseName ($counter)$ext');
    while (FileSystemEntity.typeSync(newPath) !=
        FileSystemEntityType.notFound) {
      counter++;
      newPath = FileUtils.joinPath(parent, '$baseName ($counter)$ext');
    }
    return newPath;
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
        final type = FileSystemEntity.typeSync(path);
        if (type == FileSystemEntityType.directory) {
          await Directory(path).delete(recursive: true);
        } else if (type == FileSystemEntityType.file) {
          await File(path).delete();
        } else if (type == FileSystemEntityType.link) {
          await Link(path).delete();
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

      if (FileSystemEntity.typeSync(newPath) != FileSystemEntityType.notFound) {
        _error = 'An item with that name already exists';
        notifyListeners();
        return false;
      }

      final type = FileSystemEntity.typeSync(oldPath);
      if (type == FileSystemEntityType.directory) {
        await Directory(oldPath).rename(newPath);
      } else {
        await File(oldPath).rename(newPath);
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
      if (Directory(path).existsSync()) {
        _error = 'Folder already exists';
        notifyListeners();
        return false;
      }
      await Directory(path).create();
      await loadDirectory();
      return true;
    } catch (e) {
      _error = 'Could not create folder: $e';
      notifyListeners();
      return false;
    }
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

  int getFileSize(FileSystemEntity entity) {
    try {
      if (entity is File) return entity.lengthSync();
    } catch (_) {}
    return 0;
  }

  DateTime getFileDate(FileSystemEntity entity) {
    try {
      return entity.statSync().modified;
    } catch (_) {
      return DateTime(1970);
    }
  }

  String getFileExtension(FileSystemEntity entity) {
    return FileUtils.getFileExtension(entity.path);
  }

  int getDirectoryItemCount(Directory dir) {
    final cached = _dirItemCounts[dir.path];
    if (cached != null) return cached;
    try {
      final count = dir.listSync(followLinks: false).length;
      _dirItemCounts[dir.path] = count;
      return count;
    } catch (_) {
      _dirItemCounts[dir.path] = 0;
      return 0;
    }
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  // --- Search ---

  Future<List<FileSystemEntity>> searchFiles(
    String query, {
    bool recursive = false,
  }) async {
    final results = <FileSystemEntity>[];
    if (query.isEmpty) return results;

    try {
      final dir = Directory(_currentPath);
      await for (final entity in dir.list(
        recursive: recursive,
        followLinks: false,
      )) {
        final name = FileUtils.getFileName(entity.path).toLowerCase();
        if (name.contains(query.toLowerCase())) {
          results.add(entity);
          if (results.length >= 500) break;
        }
      }
    } catch (_) {}

    return results;
  }
}
