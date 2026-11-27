import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../utils/file_utils.dart';

enum SortField { name, size, date, type }

enum SortOrder { ascending, descending }

enum ClipboardOperation { copy, move }

class FileManagerProvider extends ChangeNotifier {
  String _currentPath = '/storage/emulated/0';
  List<FileSystemEntity> _items = [];
  final Set<String> _selectedPaths = {};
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
  bool get canGoBack =>
      _currentPath != '/storage/emulated/0' && _currentPath != '/';

  List<String> get pathSegments {
    final segments = _currentPath.split('/').where((s) => s.isNotEmpty).toList();
    return segments;
  }

  FileManagerProvider() {
    _init();
  }

  Future<void> _init() async {
    try {
      final dir = await getExternalStorageDirectory();
      if (dir != null) {
        // Navigate up to /storage/emulated/0
        String path = dir.path;
        while (!path.endsWith('/0') && path.contains('/')) {
          path = path.substring(0, path.lastIndexOf('/'));
        }
        if (Directory(path).existsSync()) {
          _currentPath = path;
        }
      }
    } catch (_) {
      _currentPath = '/storage/emulated/0';
    }
    await loadDirectory();
  }

  Future<void> loadDirectory() async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final dir = Directory(_currentPath);
      if (!dir.existsSync()) {
        _error = 'Directory does not exist';
        _items = [];
        _isLoading = false;
        notifyListeners();
        return;
      }

      final allEntities = dir.listSync();
      List<FileSystemEntity> filtered;

      if (_showHiddenFiles) {
        filtered = allEntities;
      } else {
        filtered = allEntities.where((entity) {
          final name = entity.path.split(Platform.pathSeparator).last;
          return !name.startsWith('.');
        }).toList();
      }

      _items = _sortItems(filtered);
      _isLoading = false;
      _error = null;
      notifyListeners();
    } catch (e) {
      _error = 'Could not access directory: ${e.toString()}';
      _items = [];
      _isLoading = false;
      notifyListeners();
    }
  }

  List<FileSystemEntity> _sortItems(List<FileSystemEntity> items) {
    final dirs =
        items.whereType<Directory>().toList().cast<FileSystemEntity>();
    final files =
        items.where((e) => e is File || e is Link).toList();

    int Function(FileSystemEntity, FileSystemEntity) comparator;

    switch (_sortField) {
      case SortField.name:
        comparator = (a, b) {
          final nameA =
              a.path.split(Platform.pathSeparator).last.toLowerCase();
          final nameB =
              b.path.split(Platform.pathSeparator).last.toLowerCase();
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
          final nameA =
              a.path.split(Platform.pathSeparator).last.toLowerCase();
          final nameB =
              b.path.split(Platform.pathSeparator).last.toLowerCase();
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
    _navigationHistory.add(_currentPath);
    _currentPath = path;
    _selectedPaths.clear();
    await loadDirectory();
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
      final parent = Directory(_currentPath).parent.path;
      _currentPath = parent;
    }
    _selectedPaths.clear();
    await loadDirectory();
    return false;
  }

  Future<void> goHome() async {
    _navigationHistory.clear();
    _currentPath = '/storage/emulated/0';
    _selectedPaths.clear();
    await loadDirectory();
  }

  Future<void> navigateToSegment(int segmentIndex) async {
    final segments = pathSegments;
    if (segmentIndex < 0 || segmentIndex >= segments.length) return;
    final path =
        '/${segments.sublist(0, segmentIndex + 1).join('/')}';
    _navigationHistory.add(_currentPath);
    _currentPath = path;
    _selectedPaths.clear();
    await loadDirectory();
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

  // --- Clipboard ---

  void copyItems(List<String> paths) {
    _clipboardItems =
        paths.map((p) {
          if (FileSystemEntity.isDirectorySync(p)) {
            return Directory(p);
          }
          return File(p);
        }).toList();
    _clipboardOperation = ClipboardOperation.copy;
    _selectedPaths.clear();
    notifyListeners();
  }

  void moveItems(List<String> paths) {
    _clipboardItems =
        paths.map((p) {
          if (FileSystemEntity.isDirectorySync(p)) {
            return Directory(p);
          }
          return File(p);
        }).toList();
    _clipboardOperation = ClipboardOperation.move;
    _selectedPaths.clear();
    notifyListeners();
  }

  Future<void> pasteItems() async {
    if (_clipboardItems.isEmpty) return;

    _isLoading = true;
    notifyListeners();

    try {
      for (final item in _clipboardItems) {
        final name = item.path.split(Platform.pathSeparator).last;
        final destPath = '$_currentPath/$name';

        if (_clipboardOperation == ClipboardOperation.copy) {
          if (item is Directory) {
            await _copyDirectory(item, Directory(destPath));
          } else if (item is File) {
            await item.copy(_resolveConflict(destPath));
          }
        } else {
          // Move
          try {
            await item.rename(_resolveConflict(destPath));
          } catch (_) {
            // Cross-device move: copy then delete
            if (item is Directory) {
              await _copyDirectory(item, Directory(_resolveConflict(destPath)));
              await item.delete(recursive: true);
            } else if (item is File) {
              await item.copy(_resolveConflict(destPath));
              await item.delete();
            }
          }
        }
      }
      _clipboardItems = [];
      await loadDirectory();
    } catch (e) {
      _error = 'Paste failed: ${e.toString()}';
      _isLoading = false;
      notifyListeners();
    }
  }

  String _resolveConflict(String path) {
    if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
      return path;
    }
    // Entity already exists — generate a new name
    final dir = path.substring(0, path.lastIndexOf('/'));
    String name = path.split('/').last;
    final dotIndex = name.lastIndexOf('.');
    String baseName;
    String ext;
    if (dotIndex > 0) {
      baseName = name.substring(0, dotIndex);
      ext = name.substring(dotIndex);
    } else {
      baseName = name;
      ext = '';
    }

    int counter = 1;
    String newPath = '$dir/$baseName ($counter)$ext';
    while (FileSystemEntity.typeSync(newPath) != FileSystemEntityType.notFound) {
      counter++;
      newPath = '$dir/$baseName ($counter)$ext';
    }
    return newPath;
  }

  Future<void> _copyDirectory(Directory source, Directory destination) async {
    if (!destination.existsSync()) {
      await destination.create(recursive: true);
    }

    await for (final entity in source.list(recursive: false)) {
      final name = entity.path.split(Platform.pathSeparator).last;
      if (entity is Directory) {
        await _copyDirectory(
          entity,
          Directory('${destination.path}/$name'),
        );
      } else if (entity is File) {
        await entity.copy('${destination.path}/$name');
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
      _error = 'Delete failed: ${e.toString()}';
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> renameItem(String oldPath, String newName) async {
    try {
      final dir = oldPath.substring(0, oldPath.lastIndexOf('/'));
      final newPath = '$dir/$newName';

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
      _error = 'Rename failed: ${e.toString()}';
      notifyListeners();
      return false;
    }
  }

  Future<bool> createNewFolder(String name) async {
    try {
      final path = '$_currentPath/$name';
      if (Directory(path).existsSync()) {
        _error = 'Folder already exists';
        notifyListeners();
        return false;
      }
      await Directory(path).create();
      await loadDirectory();
      return true;
    } catch (e) {
      _error = 'Could not create folder: ${e.toString()}';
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
    try {
      return dir.listSync().length;
    } catch (_) {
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
      await for (final entity in dir.list(recursive: recursive)) {
        final name =
            entity.path.split(Platform.pathSeparator).last.toLowerCase();
        if (name.contains(query.toLowerCase())) {
          results.add(entity);
          if (results.length >= 500) break; // Limit results
        }
      }
    } catch (_) {}

    return results;
  }
}
