import 'file_entry.dart';

class PaneState {
  final String id; // 'left' or 'right'
  String currentPath;
  List<FileEntry> items = [];
  final Set<String> selectedPaths = {};
  final List<String> backHistory = [];
  final List<String> forwardHistory = [];
  bool isLoading = false;
  bool needsPrivilegedAccess = false;
  AccessSource currentSource = AccessSource.local;
  String? error;

  PaneState({required this.id, required this.currentPath});

  int get folderCount => items.where((e) => e.isDirectory).length;
  int get fileCount => items.where((e) => !e.isDirectory).length;
  bool get isSelectionMode => selectedPaths.isNotEmpty;
  int get selectedCount => selectedPaths.length;
  bool get canGoBackHistory => backHistory.isNotEmpty;
  bool get canGoForwardHistory => forwardHistory.isNotEmpty;
  bool get canGoUp => currentPath != '/';

  String get parentPath {
    if (currentPath == '/') return '/';
    final idx = currentPath.lastIndexOf('/');
    if (idx <= 0) return '/';
    return currentPath.substring(0, idx);
  }
}

class BookmarkEntry {
  final String name;
  final String path;

  const BookmarkEntry({required this.name, required this.path});

  Map<String, dynamic> toJson() => {'name': name, 'path': path};

  factory BookmarkEntry.fromJson(Map<String, dynamic> json) {
    return BookmarkEntry(
      name: json['name'] as String? ?? 'Folder',
      path: json['path'] as String? ?? '/storage/emulated/0',
    );
  }
}

enum AppThemeStyle { mtClassic, dark, light }
