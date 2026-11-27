import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/file_manager_provider.dart';
import '../utils/permission_helper.dart';
import '../screens/search_screen.dart';
import '../widgets/file_list_item.dart';
import '../widgets/new_folder_dialog.dart';
import '../widgets/path_breadcrumb.dart';
import '../widgets/rename_dialog.dart';
import '../widgets/sort_dialog.dart';

class FileManagerScreen extends StatefulWidget {
  const FileManagerScreen({super.key});

  @override
  State<FileManagerScreen> createState() => _FileManagerScreenState();
}

class _FileManagerScreenState extends State<FileManagerScreen> {
  bool _permissionChecked = false;
  bool _showFabMenu = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkPermission();
    });
  }

  Future<void> _checkPermission() async {
    if (!mounted) return;
    final granted = await PermissionHelper.requestStoragePermission(context);
    if (granted && mounted) {
      setState(() => _permissionChecked = true);
      context.read<FileManagerProvider>().loadDirectory();
    } else if (mounted) {
      setState(() => _permissionChecked = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FileManagerProvider>();
    final theme = Theme.of(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (provider.isSelectionMode) {
          provider.clearSelection();
          return;
        }
        if (_showFabMenu) {
          setState(() => _showFabMenu = false);
          return;
        }
        if (provider.canGoBack) {
          await provider.goBack();
        } else {
          if (context.mounted) {
            Navigator.of(context).maybePop();
          }
        }
      },
      child: Scaffold(
        appBar: _buildAppBar(provider, theme),
        body: Column(
          children: [
            const PathBreadcrumb(),
            Expanded(
              child: Stack(
                children: [
                  _buildBody(provider, theme),
                  if (_showFabMenu) _buildFabOverlay(provider, theme),
                ],
              ),
            ),
          ],
        ),
        floatingActionButton:
            provider.isSelectionMode ? null : _buildFab(provider, theme),
        bottomNavigationBar:
            provider.isSelectionMode
                ? _buildSelectionBar(provider, theme)
                : null,
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(
    FileManagerProvider provider,
    ThemeData theme,
  ) {
    if (provider.isSelectionMode) {
      return AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => provider.clearSelection(),
        ),
        title: Text('${provider.selectedCount} selected'),
        actions: [
          IconButton(
            icon: const Icon(Icons.select_all),
            tooltip: 'Select all',
            onPressed: () => provider.selectAll(),
          ),
        ],
      );
    }

    final pathName = provider.currentPath.split('/').last;

    return AppBar(
      leading: provider.canGoBack
          ? IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () => provider.goBack(),
            )
          : IconButton(
              icon: const Icon(Icons.phone_android),
              onPressed: () => provider.goHome(),
            ),
      title: Text(
        pathName.isEmpty ? 'File Manager' : pathName,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.search),
          tooltip: 'Search',
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ChangeNotifierProvider.value(
                  value: provider,
                  child: const SearchScreen(),
                ),
              ),
            );
          },
        ),
        IconButton(
          icon: const Icon(Icons.sort),
          tooltip: 'Sort',
          onPressed: () => SortDialog.show(context),
        ),
        PopupMenuButton<String>(
          onSelected: (value) {
            switch (value) {
              case 'hidden':
                provider.toggleHiddenFiles();
                break;
              case 'home':
                provider.goHome();
                break;
              case 'refresh':
                provider.loadDirectory();
                break;
            }
          },
          itemBuilder: (_) => [
            CheckedPopupMenuItem<String>(
              value: 'hidden',
              checked: provider.showHiddenFiles,
              child: const Text('Show hidden files'),
            ),
            const PopupMenuItem(
              value: 'home',
              child: ListTile(
                leading: Icon(Icons.home),
                title: Text('Go to Home'),
                dense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
            const PopupMenuItem(
              value: 'refresh',
              child: ListTile(
                leading: Icon(Icons.refresh),
                title: Text('Refresh'),
                dense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBody(FileManagerProvider provider, ThemeData theme) {
    if (provider.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (provider.error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 64,
                color: theme.colorScheme.error,
              ),
              const SizedBox(height: 16),
              Text(
                provider.error!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () => provider.loadDirectory(),
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (provider.items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.folder_open,
              size: 72,
              color: theme.colorScheme.onSurfaceVariant.withOpacity(0.3),
            ),
            const SizedBox(height: 16),
            Text(
              'This folder is empty',
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant.withOpacity(0.6),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Create a new folder or paste items here',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant.withOpacity(0.4),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => provider.loadDirectory(),
      child: ListView.builder(
        padding: const EdgeInsets.only(top: 8, bottom: 88),
        itemCount: provider.items.length,
        itemBuilder: (context, index) {
          return FileListItem(entity: provider.items[index]);
        },
      ),
    );
  }

  Widget _buildFab(FileManagerProvider provider, ThemeData theme) {
    return FloatingActionButton(
      onPressed: () {
        setState(() => _showFabMenu = !_showFabMenu);
      },
      child: AnimatedRotation(
        turns: _showFabMenu ? 0.125 : 0,
        duration: const Duration(milliseconds: 200),
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _buildFabOverlay(FileManagerProvider provider, ThemeData theme) {
    return GestureDetector(
      onTap: () => setState(() => _showFabMenu = false),
      child: Container(
        color: Colors.black26,
        child: Align(
          alignment: Alignment.bottomRight,
          child: Padding(
            padding: const EdgeInsets.only(right: 16, bottom: 80),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (provider.hasClipboard)
                  _buildFabMenuItem(
                    icon: Icons.paste,
                    label: provider.clipboardOperation == ClipboardOperation.copy
                        ? 'Paste (Copy)'
                        : 'Paste (Move)',
                    onTap: () async {
                      setState(() => _showFabMenu = false);
                      await provider.pasteItems();
                      if (provider.error != null && mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(provider.error!),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                        provider.clearError();
                      }
                    },
                    theme: theme,
                  ),
                const SizedBox(height: 12),
                _buildFabMenuItem(
                  icon: Icons.create_new_folder,
                  label: 'New Folder',
                  onTap: () async {
                    setState(() => _showFabMenu = false);
                    final name = await NewFolderDialog.show(context);
                    if (name != null) {
                      final success = await provider.createNewFolder(name);
                      if (!success && mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content:
                                Text(provider.error ?? 'Could not create folder'),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                        provider.clearError();
                      }
                    }
                  },
                  theme: theme,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFabMenuItem({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    required ThemeData theme,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(8),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.15),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Text(
            label,
            style: theme.textTheme.labelLarge,
          ),
        ),
        const SizedBox(width: 12),
        FloatingActionButton.small(
          heroTag: label,
          onPressed: onTap,
          child: Icon(icon),
        ),
      ],
    );
  }

  Widget _buildSelectionBar(FileManagerProvider provider, ThemeData theme) {
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _buildBottomAction(
                icon: Icons.copy,
                label: 'Copy',
                onTap: () {
                  provider.copyItems(provider.selectedPaths.toList());
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        '${provider.clipboardItems.length} item(s) copied',
                      ),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
                theme: theme,
              ),
              _buildBottomAction(
                icon: Icons.drive_file_move_outline,
                label: 'Move',
                onTap: () {
                  provider.moveItems(provider.selectedPaths.toList());
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        '${provider.clipboardItems.length} item(s) marked for move',
                      ),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
                theme: theme,
              ),
              _buildBottomAction(
                icon: Icons.delete_outline,
                label: 'Delete',
                color: theme.colorScheme.error,
                onTap: () async {
                  final count = provider.selectedCount;
                  final confirm = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      icon: const Icon(Icons.delete_forever),
                      title: const Text('Delete'),
                      content: Text(
                        'Delete $count selected item${count == 1 ? '' : 's'}? This cannot be undone.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: theme.colorScheme.error,
                          ),
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Delete'),
                        ),
                      ],
                    ),
                  );
                  if (confirm == true) {
                    await provider.deleteItems(provider.selectedPaths.toList());
                  }
                },
                theme: theme,
              ),
              _buildBottomAction(
                icon: Icons.more_horiz,
                label: 'More',
                onTap: () {
                  _showMoreOptions(provider, theme);
                },
                theme: theme,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomAction({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    required ThemeData theme,
    Color? color,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(height: 4),
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }

  void _showMoreOptions(FileManagerProvider provider, ThemeData theme) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 12, bottom: 8),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurfaceVariant.withOpacity(0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              if (provider.selectedCount == 1)
                ListTile(
                  leading: const Icon(Icons.edit),
                  title: const Text('Rename'),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final path = provider.selectedPaths.first;
                    final currentName = path.split('/').last;
                    final newName =
                        await RenameDialog.show(context, currentName);
                    if (newName != null && newName != currentName) {
                      final success =
                          await provider.renameItem(path, newName);
                      if (!success && mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              provider.error ?? 'Rename failed',
                            ),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                        provider.clearError();
                      }
                    }
                  },
                ),
              ListTile(
                leading: const Icon(Icons.select_all),
                title: const Text('Select all'),
                onTap: () {
                  Navigator.pop(ctx);
                  provider.selectAll();
                },
              ),
              ListTile(
                leading: const Icon(Icons.deselect),
                title: const Text('Deselect all'),
                onTap: () {
                  Navigator.pop(ctx);
                  provider.clearSelection();
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
