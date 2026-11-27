import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/file_entry.dart';
import '../models/pane_state.dart';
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
  late final PaneState leftPane = PaneState(
    id: 'left',
    currentPath: '/storage/emulated/0',
  );
  late final PaneState rightPane = PaneState(
    id: 'right',
    currentPath: '/storage/emulated/0',
  );
  String _activePaneId = 'left';
  bool _isDualPane = true;
  bool _compareHighlight = false;
  AppThemeStyle _themeStyle = AppThemeStyle.mtClassic;

  final Map<String, int> _dirItemCounts = {};
  List<FileEntry> _clipboardItems = [];
  ClipboardOperation _clipboardOperation = ClipboardOperation.copy;
  SortField _sortField = SortField.name;
  SortOrder _sortOrder = SortOrder.ascending;
  bool _foldersFirst = true;
  bool _showHiddenFiles = false;
  ShizukuStatus _shizukuStatus = const ShizukuStatus();
  DiskSpaceInfo _diskSpace = const DiskSpaceInfo();
  List<BookmarkEntry> _bookmarks = [];
  String? _settingsFilePath;

  // Pane getters
  PaneState get activePane => _activePaneId == 'right' ? rightPane : leftPane;
  PaneState get inactivePane => _activePaneId == 'right' ? leftPane : rightPane;
  String get activePaneId => _activePaneId;
  bool get isDualPane => _isDualPane;
  bool get compareHighlight => _compareHighlight;
  AppThemeStyle get themeStyle => _themeStyle;
  DiskSpaceInfo get diskSpace => _diskSpace;
  List<BookmarkEntry> get bookmarks => List.unmodifiable(_bookmarks);

  // Active pane shortcut getters
  String get homePath => _homePath;
  String get currentPath => activePane.currentPath;
  List<FileEntry> get items => activePane.items;
  Set<String> get selectedPaths => activePane.selectedPaths;
  List<FileEntry> get clipboardItems => _clipboardItems;
  ClipboardOperation get clipboardOperation => _clipboardOperation;
  SortField get sortField => _sortField;
  SortOrder get sortOrder => _sortOrder;
  bool get foldersFirst => _foldersFirst;
  bool get showHiddenFiles => _showHiddenFiles;
  bool get isLoading => activePane.isLoading;
  bool get needsPrivilegedAccess => activePane.needsPrivilegedAccess;
  AccessSource get currentSource => activePane.currentSource;
  ShizukuStatus get shizukuStatus => _shizukuStatus;
  String? get error => activePane.error;
  bool get hasClipboard => _clipboardItems.isNotEmpty;
  bool get isSelectionMode => activePane.isSelectionMode;
  int get selectedCount => activePane.selectedCount;
  bool get canGoBack =>
      activePane.currentPath != _homePath && activePane.currentPath != '/';

  List<String> get pathSegments {
    return activePane.currentPath
        .split('/')
        .where((s) => s.isNotEmpty)
        .toList();
  }

  FileManagerProvider() {
    _init();
  }

  PaneState paneById(String id) => id == 'right' ? rightPane : leftPane;

  Future<void> _init() async {
    try {
      final dir = await getExternalStorageDirectory();
      if (dir != null) {
        final androidIndex = dir.path.indexOf('/Android/');
        if (androidIndex > 0) {
          final rootPath = dir.path.substring(0, androidIndex);
          if (Directory(rootPath).existsSync()) {
            _homePath = rootPath;
          }
        }
      }
    } catch (_) {
      _homePath = '/storage/emulated/0';
    }

    leftPane.currentPath = _homePath;
    rightPane.currentPath = _homePath;
    await _loadSettings();
    await refreshDiskSpace();
    await Future.wait([loadPane(leftPane), loadPane(rightPane)]);
  }

  Future<void> _loadSettings() async {
    try {
      final supportDir = await getApplicationSupportDirectory();
      _settingsFilePath = FileUtils.joinPath(supportDir.path, 'settings.json');
      final file = File(_settingsFilePath!);
      if (file.existsSync()) {
        final data = jsonDecode(await file.readAsString());
        if (data is Map<String, dynamic>) {
          _isDualPane = data['isDualPane'] as bool? ?? true;
          _showHiddenFiles = data['showHiddenFiles'] as bool? ?? false;
          final themeName = data['themeStyle'] as String? ?? 'mtClassic';
          _themeStyle = AppThemeStyle.values.firstWhere(
            (e) => e.name == themeName,
            orElse: () => AppThemeStyle.mtClassic,
          );
          final lp = data['leftPath'] as String?;
          final rp = data['rightPath'] as String?;
          if (lp != null && lp.isNotEmpty) leftPane.currentPath = lp;
          if (rp != null && rp.isNotEmpty) rightPane.currentPath = rp;
          final rawBookmarks = data['bookmarks'] as List<dynamic>?;
          if (rawBookmarks != null) {
            _bookmarks = rawBookmarks
                .whereType<Map<String, dynamic>>()
                .map(BookmarkEntry.fromJson)
                .toList();
          }
        }
      }
    } catch (_) {}

    if (_bookmarks.isEmpty) {
      _bookmarks = [
        BookmarkEntry(name: 'Internal Storage', path: _homePath),
        BookmarkEntry(
          name: 'Download',
          path: FileUtils.joinPath(_homePath, 'Download'),
        ),
        BookmarkEntry(
          name: 'Documents',
          path: FileUtils.joinPath(_homePath, 'Documents'),
        ),
        BookmarkEntry(
          name: 'Android/data',
          path: FileUtils.joinPath(_homePath, 'Android/data'),
        ),
        BookmarkEntry(
          name: 'Android/obb',
          path: FileUtils.joinPath(_homePath, 'Android/obb'),
        ),
      ];
    }
  }

  Future<void> _saveSettings() async {
    final path = _settingsFilePath;
    if (path == null) return;
    try {
      final payload = {
        'isDualPane': _isDualPane,
        'showHiddenFiles': _showHiddenFiles,
        'themeStyle': _themeStyle.name,
        'leftPath': leftPane.currentPath,
        'rightPath': rightPane.currentPath,
        'bookmarks': _bookmarks.map((b) => b.toJson()).toList(),
      };
      await File(path).writeAsString(jsonEncode(payload));
    } catch (_) {}
  }

  void setActivePane(String paneId) {
    if (_activePaneId == paneId) return;
    _activePaneId = paneId;
    notifyListeners();
    refreshDiskSpace();
  }

  void toggleDualPane() {
    _isDualPane = !_isDualPane;
    _saveSettings();
    notifyListeners();
  }

  void setThemeStyle(AppThemeStyle style) {
    _themeStyle = style;
    _saveSettings();
    notifyListeners();
  }

  void syncOtherPaneToActive() {
    final target = inactivePane;
    target.backHistory.add(target.currentPath);
    target.forwardHistory.clear();
    target.currentPath = activePane.currentPath;
    target.selectedPaths.clear();
    _saveSettings();
    loadPane(target);
  }

  void swapPanes() {
    final tmpPath = leftPane.currentPath;
    leftPane.currentPath = rightPane.currentPath;
    rightPane.currentPath = tmpPath;
    leftPane.selectedPaths.clear();
    rightPane.selectedPaths.clear();
    _saveSettings();
    reloadBothPanes();
  }

  void toggleCompareHighlight() {
    _compareHighlight = !_compareHighlight;
    notifyListeners();
  }

  bool isCompareHighlighted(PaneState pane, FileEntry entry) {
    if (!_compareHighlight || !_isDualPane) return false;
    final other = pane.id == 'left' ? rightPane : leftPane;
    for (final otherEntry in other.items) {
      if (otherEntry.name == entry.name &&
          otherEntry.isDirectory == entry.isDirectory) {
        if (entry.isDirectory) return false;
        return otherEntry.size != entry.size;
      }
    }
    return true;
  }

  bool isBookmarked(String path) {
    final norm = FileUtils.normalizePath(path);
    return _bookmarks.any((b) => FileUtils.normalizePath(b.path) == norm);
  }

  Future<void> toggleBookmarkCurrent() async {
    final norm = FileUtils.normalizePath(activePane.currentPath);
    if (isBookmarked(norm)) {
      _bookmarks.removeWhere((b) => FileUtils.normalizePath(b.path) == norm);
    } else {
      final label = FileUtils.getFileName(norm);
      _bookmarks.add(
        BookmarkEntry(
          name: label.isEmpty || label == '/' ? 'Root' : label,
          path: norm,
        ),
      );
    }
    await _saveSettings();
    notifyListeners();
  }

  Future<void> removeBookmark(String path) async {
    final norm = FileUtils.normalizePath(path);
    _bookmarks.removeWhere((b) => FileUtils.normalizePath(b.path) == norm);
    await _saveSettings();
    notifyListeners();
  }

  Future<void> refreshDiskSpace() async {
    _diskSpace = await PrivilegedFsService.getDiskSpace(activePane.currentPath);
    notifyListeners();
  }

  Future<void> refreshShizukuStatus() async {
    _shizukuStatus = await PrivilegedFsService.getShizukuStatus();
    notifyListeners();
  }

  Future<ShizukuStatus> connectShizuku() async {
    _shizukuStatus = await PrivilegedFsService.connectShizuku();
    notifyListeners();
    if (_shizukuStatus.connected) {
      await reloadBothPanes();
    }
    return _shizukuStatus;
  }

  Future<bool> requestSafForCurrentOrPath([
    String? path,
    PaneState? pane,
  ]) async {
    final targetPane = pane ?? activePane;
    final target = FileUtils.normalizePath(path ?? targetPane.currentPath);
    final granted = await PrivilegedFsService.requestSafTree(target);
    if (granted) {
      await loadPane(targetPane);
    }
    return granted;
  }

  Future<void> loadDirectory() => loadPane(activePane);

  Future<void> reloadBothPanes() async {
    await refreshDiskSpace();
    await Future.wait([
      loadPane(leftPane),
      if (_isDualPane) loadPane(rightPane),
    ]);
  }

  Future<void> loadPane(PaneState pane) async {
    pane.isLoading = true;
    pane.error = null;
    pane.needsPrivilegedAccess = false;
    _dirItemCounts.clear();
    notifyListeners();

    _shizukuStatus = await PrivilegedFsService.getShizukuStatus();

    if (!FileUtils.isRestrictedAndroidPath(pane.currentPath) ||
        !_shizukuStatus.connected) {
      try {
        final dir = Directory(pane.currentPath);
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

          pane.items = _sortItems(entries);
          pane.currentSource = AccessSource.local;
          pane.isLoading = false;
          pane.needsPrivilegedAccess = false;
          pane.error = null;
          notifyListeners();
          return;
        }
      } on FileSystemException {
        // Fall through to Shizuku / SAF
      } catch (_) {
        // Fall through to Shizuku / SAF
      }
    }

    final priv = await PrivilegedFsService.listDir(
      pane.currentPath,
      showHidden: _showHiddenFiles,
    );

    if (priv.ok) {
      pane.items = _sortItems(priv.items);
      pane.currentSource = priv.source;
      pane.isLoading = false;
      pane.needsPrivilegedAccess = false;
      pane.error = null;
      notifyListeners();
      return;
    }

    final dirExistsLocally = Directory(pane.currentPath).existsSync();
    final isRestricted = FileUtils.isRestrictedAndroidPath(pane.currentPath);

    if (isRestricted || dirExistsLocally) {
      pane.needsPrivilegedAccess = true;
      pane.error =
          priv.error ?? 'Restricted folder requires Shizuku or SAF access';
    } else {
      pane.error = 'Directory does not exist: ${pane.currentPath}';
    }
    pane.items = [];
    pane.isLoading = false;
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

  Future<void> navigateTo(String path, {PaneState? pane}) async {
    final targetPane = pane ?? activePane;
    _activePaneId = targetPane.id;
    final normalized = FileUtils.normalizePath(path);
    if (normalized == targetPane.currentPath) {
      notifyListeners();
      return;
    }
    targetPane.backHistory.add(targetPane.currentPath);
    targetPane.forwardHistory.clear();
    targetPane.currentPath = normalized;
    targetPane.selectedPaths.clear();
    _saveSettings();
    await loadPane(targetPane);
    await refreshDiskSpace();
  }

  Future<bool> navigateToCustomPath(String rawPath, {PaneState? pane}) async {
    final targetPane = pane ?? activePane;
    final normalized = FileUtils.normalizePath(rawPath);
    if (normalized.isEmpty) {
      targetPane.error = 'Path cannot be empty';
      notifyListeners();
      return false;
    }

    final isRestricted = FileUtils.isRestrictedAndroidPath(normalized);
    final localExists = Directory(normalized).existsSync();
    final privIsDir = !localExists
        ? await PrivilegedFsService.isDirectory(normalized)
        : false;

    if (!localExists && !privIsDir && !isRestricted) {
      targetPane.error = 'Folder not found: $normalized';
      notifyListeners();
      return false;
    }

    await navigateTo(normalized, pane: targetPane);
    return true;
  }

  Future<bool> goBackHistory({PaneState? pane}) async {
    final targetPane = pane ?? activePane;
    if (targetPane.selectedPaths.isNotEmpty) {
      clearSelection(pane: targetPane);
      return false;
    }
    if (targetPane.backHistory.isEmpty) {
      if (targetPane.currentPath != _homePath &&
          targetPane.currentPath != '/') {
        await goUpPane(pane: targetPane);
        return false;
      }
      return true;
    }
    targetPane.forwardHistory.add(targetPane.currentPath);
    targetPane.currentPath = targetPane.backHistory.removeLast();
    targetPane.selectedPaths.clear();
    _saveSettings();
    await loadPane(targetPane);
    return false;
  }

  Future<void> goForwardHistory({PaneState? pane}) async {
    final targetPane = pane ?? activePane;
    if (targetPane.forwardHistory.isEmpty) return;
    targetPane.backHistory.add(targetPane.currentPath);
    targetPane.currentPath = targetPane.forwardHistory.removeLast();
    targetPane.selectedPaths.clear();
    _saveSettings();
    await loadPane(targetPane);
  }

  Future<void> goUpPane({PaneState? pane}) async {
    final targetPane = pane ?? activePane;
    if (!targetPane.canGoUp) return;
    await navigateTo(targetPane.parentPath, pane: targetPane);
  }

  Future<bool> goBack() => goBackHistory(pane: activePane);

  Future<void> goHome({PaneState? pane}) async {
    final targetPane = pane ?? activePane;
    targetPane.backHistory.add(targetPane.currentPath);
    targetPane.forwardHistory.clear();
    targetPane.currentPath = _homePath;
    targetPane.selectedPaths.clear();
    _saveSettings();
    await loadPane(targetPane);
    await refreshDiskSpace();
  }

  Future<void> navigateToSegment(int segmentIndex) async {
    final segments = pathSegments;
    if (segmentIndex < 0 || segmentIndex >= segments.length) return;
    final path = '/${segments.sublist(0, segmentIndex + 1).join('/')}';
    await navigateTo(path, pane: activePane);
  }

  // --- Selection ---

  void toggleSelect(String path, {PaneState? pane}) {
    final targetPane = pane ?? activePane;
    _activePaneId = targetPane.id;
    if (targetPane.selectedPaths.contains(path)) {
      targetPane.selectedPaths.remove(path);
    } else {
      targetPane.selectedPaths.add(path);
    }
    notifyListeners();
  }

  void selectAll({PaneState? pane}) {
    final targetPane = pane ?? activePane;
    targetPane.selectedPaths.clear();
    for (final item in targetPane.items) {
      targetPane.selectedPaths.add(item.path);
    }
    notifyListeners();
  }

  void invertSelection({PaneState? pane}) {
    final targetPane = pane ?? activePane;
    final all = targetPane.items.map((e) => e.path).toSet();
    final next = all.difference(targetPane.selectedPaths);
    targetPane.selectedPaths
      ..clear()
      ..addAll(next);
    notifyListeners();
  }

  void clearSelection({PaneState? pane}) {
    final targetPane = pane ?? activePane;
    targetPane.selectedPaths.clear();
    notifyListeners();
  }

  // --- Clipboard, Dual-Pane & Path Transfer ---

  Future<List<FileEntry>> _entriesFromPaths(List<String> paths) async {
    final result = <FileEntry>[];
    for (final raw in paths) {
      final p = FileUtils.normalizePath(raw);
      FileEntry? existing;
      for (final item in activePane.items) {
        if (item.path == p) {
          existing = item;
          break;
        }
      }
      if (existing == null) {
        for (final item in inactivePane.items) {
          if (item.path == p) {
            existing = item;
            break;
          }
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
            source: activePane.currentSource,
          ),
        );
      }
    }
    return result;
  }

  Future<void> copyItems(List<String> paths) async {
    _clipboardItems = await _entriesFromPaths(paths);
    _clipboardOperation = ClipboardOperation.copy;
    activePane.selectedPaths.clear();
    notifyListeners();
  }

  Future<void> moveItems(List<String> paths) async {
    _clipboardItems = await _entriesFromPaths(paths);
    _clipboardOperation = ClipboardOperation.move;
    activePane.selectedPaths.clear();
    notifyListeners();
  }

  Future<TransferResult> transferToOtherPane({
    required List<String> sourcePaths,
    required ClipboardOperation operation,
  }) async {
    return copyOrMoveToPath(
      sourcePaths: sourcePaths,
      destinationPath: inactivePane.currentPath,
      operation: operation,
      createDestination: false,
    );
  }

  Future<void> pasteItems() async {
    if (_clipboardItems.isEmpty) return;

    final result = await _transferEntities(
      entities: _clipboardItems,
      destinationDirPath: activePane.currentPath,
      operation: _clipboardOperation,
      createDestination: false,
    );

    if (!result.hasError) {
      _clipboardItems = [];
      await reloadBothPanes();
    } else {
      activePane.error = result.errorMessage;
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
      activePane.selectedPaths.clear();
      await reloadBothPanes();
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

    activePane.isLoading = true;
    activePane.error = null;
    notifyListeners();

    int successCount = 0;
    int skippedCount = 0;

    try {
      final destIsRestricted = FileUtils.isRestrictedAndroidPath(destDirNorm);
      final destType = FileSystemEntity.typeSync(destDirNorm);

      if (destType == FileSystemEntityType.file) {
        activePane.isLoading = false;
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
            activePane.isLoading = false;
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
            activePane.isLoading = false;
            notifyListeners();
            return TransferResult(
              errorMessage: 'Could not create destination folder: $destDirNorm',
            );
          }
        } else {
          activePane.isLoading = false;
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
          activePane.isLoading = false;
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
            activePane.isLoading = false;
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

      activePane.isLoading = false;
      notifyListeners();
      return TransferResult(
        successCount: successCount,
        skippedCount: skippedCount,
      );
    } catch (e) {
      activePane.isLoading = false;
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
    activePane.isLoading = true;
    notifyListeners();

    try {
      for (final path in paths) {
        bool deleted = false;
        if (!FileUtils.isRestrictedAndroidPath(path) &&
            activePane.currentSource == AccessSource.local) {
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
      activePane.selectedPaths.clear();
      await reloadBothPanes();
    } catch (e) {
      activePane.error = 'Delete failed: $e';
      activePane.isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> renameItem(
    String oldPath,
    String newName, {
    bool reload = true,
  }) async {
    try {
      final parentDir = FileUtils.normalizePath(Directory(oldPath).parent.path);
      final newPath = FileUtils.joinPath(parentDir, newName);

      if (await _existsAny(newPath)) {
        activePane.error = 'An item with that name already exists';
        notifyListeners();
        return false;
      }

      bool renamed = false;
      if (!FileUtils.isRestrictedAndroidPath(oldPath) &&
          activePane.currentSource == AccessSource.local) {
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
        activePane.error = 'Rename failed (check Shizuku or SAF permission)';
        notifyListeners();
        return false;
      }

      if (reload) {
        activePane.selectedPaths.clear();
        await reloadBothPanes();
      }
      return true;
    } catch (e) {
      activePane.error = 'Rename failed: $e';
      notifyListeners();
      return false;
    }
  }

  Future<int> batchRename(List<MapEntry<String, String>> oldToNewNames) async {
    int count = 0;
    for (final pair in oldToNewNames) {
      final currentName = FileUtils.getFileName(pair.key);
      if (pair.value.isEmpty || pair.value == currentName) continue;
      final ok = await renameItem(pair.key, pair.value, reload: false);
      if (ok) count++;
    }
    activePane.selectedPaths.clear();
    await reloadBothPanes();
    return count;
  }

  Future<bool> createNewFolder(String name) async {
    try {
      final path = FileUtils.joinPath(activePane.currentPath, name);
      if (await _existsAny(path)) {
        activePane.error = 'Folder already exists';
        notifyListeners();
        return false;
      }

      bool created = false;
      if (!FileUtils.isRestrictedAndroidPath(path) &&
          activePane.currentSource == AccessSource.local) {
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
        activePane.error = 'Could not create folder (check permissions)';
        notifyListeners();
        return false;
      }

      await reloadBothPanes();
      return true;
    } catch (e) {
      activePane.error = 'Could not create folder: $e';
      notifyListeners();
      return false;
    }
  }

  Future<FileEntry?> createNewFile(String name, {String content = ''}) async {
    try {
      final targetPath = FileUtils.joinPath(activePane.currentPath, name);
      if (await _existsAny(targetPath)) {
        activePane.error = 'File already exists';
        notifyListeners();
        return null;
      }

      bool created = false;
      if (!FileUtils.isRestrictedAndroidPath(targetPath) &&
          activePane.currentSource == AccessSource.local) {
        try {
          await File(targetPath).writeAsString(content);
          created = true;
        } on FileSystemException {
          created = false;
        }
      }

      if (!created) {
        created = await writeTextContent(targetPath, content);
      }

      if (!created) {
        activePane.error = 'Could not create file (check permissions)';
        notifyListeners();
        return null;
      }

      await reloadBothPanes();
      return FileEntry(
        path: targetPath,
        name: name,
        isDirectory: false,
        size: content.length,
        modified: DateTime.now(),
        source: activePane.currentSource,
      );
    } catch (e) {
      activePane.error = 'Could not create file: $e';
      notifyListeners();
      return null;
    }
  }

  Future<String?> readTextContent(FileEntry entry) async {
    const maxTextBytes = 10 * 1024 * 1024; // 10 MB
    try {
      if (entry.source == AccessSource.local &&
          !FileUtils.isRestrictedAndroidPath(entry.path)) {
        final f = File(entry.path);
        if (await f.length() > maxTextBytes) {
          throw Exception('File is too large (> 10 MB) for text viewer');
        }
        final bytes = await f.readAsBytes();
        return utf8.decode(bytes, allowMalformed: true);
      }
      final tmp = await PrivilegedFsService.prepareTempCopy(entry.path);
      if (tmp == null) return null;
      final f = File(tmp);
      if (await f.length() > maxTextBytes) {
        await f.delete();
        throw Exception('File is too large (> 10 MB) for text viewer');
      }
      final bytes = await f.readAsBytes();
      await f.delete();
      return utf8.decode(bytes, allowMalformed: true);
    } catch (e) {
      rethrow;
    }
  }

  Future<bool> writeTextContent(String targetPath, String content) async {
    if (!FileUtils.isRestrictedAndroidPath(targetPath)) {
      try {
        await File(targetPath).writeAsString(content);
        await reloadBothPanes();
        return true;
      } on FileSystemException {
        // Fall through to privileged copy
      }
    }

    try {
      final tmpDir = await getTemporaryDirectory();
      final tmpFile = File(
        FileUtils.joinPath(
          tmpDir.path,
          'edit_${DateTime.now().millisecondsSinceEpoch}.tmp',
        ),
      );
      await tmpFile.writeAsString(content);
      final ok = await PrivilegedFsService.copyPath(tmpFile.path, targetPath);
      if (tmpFile.existsSync()) await tmpFile.delete();
      if (ok) await reloadBothPanes();
      return ok;
    } catch (_) {
      return false;
    }
  }

  Future<OperationResult> zipItems(
    List<String> srcPaths,
    String destZipPath,
  ) async {
    activePane.isLoading = true;
    notifyListeners();
    final res = await PrivilegedFsService.zipPaths(srcPaths, destZipPath);
    activePane.isLoading = false;
    if (res.ok) {
      activePane.selectedPaths.clear();
      await reloadBothPanes();
    } else {
      notifyListeners();
    }
    return res;
  }

  Future<OperationResult> unzipArchive(
    String zipPath,
    String destDirPath,
  ) async {
    activePane.isLoading = true;
    notifyListeners();
    final res = await PrivilegedFsService.unzipFile(zipPath, destDirPath);
    activePane.isLoading = false;
    if (res.ok) {
      await reloadBothPanes();
    } else {
      notifyListeners();
    }
    return res;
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
    leftPane.items = _sortItems(leftPane.items);
    rightPane.items = _sortItems(rightPane.items);
    notifyListeners();
  }

  void setSortOrder(SortOrder order) {
    _sortOrder = order;
    leftPane.items = _sortItems(leftPane.items);
    rightPane.items = _sortItems(rightPane.items);
    notifyListeners();
  }

  void setFoldersFirst(bool value) {
    _foldersFirst = value;
    leftPane.items = _sortItems(leftPane.items);
    rightPane.items = _sortItems(rightPane.items);
    notifyListeners();
  }

  void toggleHiddenFiles() {
    _showHiddenFiles = !_showHiddenFiles;
    _saveSettings();
    reloadBothPanes();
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
    activePane.error = null;
    notifyListeners();
  }

  // --- Search ---

  Future<List<FileEntry>> searchFiles(
    String query, {
    bool recursive = false,
  }) async {
    if (query.isEmpty) return [];

    if (activePane.currentSource != AccessSource.local ||
        FileUtils.isRestrictedAndroidPath(activePane.currentPath)) {
      return await PrivilegedFsService.searchFiles(
        activePane.currentPath,
        query,
        recursive: recursive,
        limit: 300,
      );
    }

    final results = <FileEntry>[];
    try {
      final dir = Directory(activePane.currentPath);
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
