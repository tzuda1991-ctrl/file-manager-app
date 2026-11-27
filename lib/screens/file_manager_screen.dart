import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/pane_state.dart';
import '../providers/file_manager_provider.dart';
import '../screens/search_screen.dart';
import '../screens/text_editor_screen.dart';
import '../services/privileged_fs_service.dart';
import '../utils/file_utils.dart';
import '../utils/permission_helper.dart';
import '../widgets/batch_rename_dialog.dart';
import '../widgets/file_options_dialog.dart';
import '../widgets/file_pane_view.dart';
import '../widgets/file_properties_dialog.dart';
import '../widgets/go_to_path_dialog.dart';
import '../widgets/new_file_dialog.dart';
import '../widgets/new_folder_dialog.dart';
import '../widgets/path_breadcrumb.dart';
import '../widgets/path_transfer_dialog.dart';
import '../widgets/rename_dialog.dart';
import '../widgets/sort_dialog.dart';
import '../widgets/zip_dialogs.dart';

class FileManagerScreen extends StatefulWidget {
  const FileManagerScreen({super.key});

  @override
  State<FileManagerScreen> createState() => _FileManagerScreenState();
}

class _FileManagerScreenState extends State<FileManagerScreen>
    with WidgetsBindingObserver {
  bool _hasPermission = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkPermission();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncOnResume();
    }
  }

  Future<void> _syncOnResume() async {
    final granted = await PermissionHelper.hasStoragePermission();
    if (!mounted) return;
    final provider = context.read<FileManagerProvider>();
    await provider.refreshShizukuStatus();
    if (!mounted) return;

    if (granted && (!_hasPermission || provider.error != null)) {
      setState(() => _hasPermission = true);
      await provider.reloadBothPanes();
    } else if (!granted && _hasPermission) {
      setState(() => _hasPermission = false);
    } else if (provider.needsPrivilegedAccess &&
        provider.shizukuStatus.running &&
        provider.shizukuStatus.permitted) {
      await provider.connectShizuku();
    }
  }

  Future<void> _checkPermission() async {
    if (!mounted) return;
    final granted = await PermissionHelper.requestStoragePermission(context);
    if (!mounted) return;
    setState(() => _hasPermission = granted);
    if (granted) {
      context.read<FileManagerProvider>().reloadBothPanes();
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FileManagerProvider>();
    final theme = Theme.of(context);
    final activePane = provider.activePane;
    final canPop =
        !activePane.isSelectionMode &&
        !activePane.canGoBackHistory &&
        activePane.currentPath == provider.homePath;

    return PopScope(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        await provider.goBackHistory(pane: activePane);
      },
      child: Scaffold(
        drawer: _buildDrawer(provider, theme),
        appBar: _buildAppBar(provider, theme),
        body: !_hasPermission
            ? _buildPermissionPrompt(theme)
            : Column(
                children: [
                  if (!provider.isDualPane) const PathBreadcrumb(),
                  Expanded(
                    child: provider.isDualPane
                        ? Row(
                            children: [
                              Expanded(
                                child: FilePaneView(
                                  pane: provider.leftPane,
                                  isActive: provider.activePaneId == 'left',
                                  isDualPane: true,
                                ),
                              ),
                              const VerticalDivider(width: 1, thickness: 1),
                              Expanded(
                                child: FilePaneView(
                                  pane: provider.rightPane,
                                  isActive: provider.activePaneId == 'right',
                                  isDualPane: true,
                                ),
                              ),
                            ],
                          )
                        : FilePaneView(
                            pane: provider.activePane,
                            isActive: true,
                            isDualPane: false,
                          ),
                  ),
                ],
              ),
        bottomNavigationBar: !_hasPermission
            ? null
            : provider.isSelectionMode
            ? _buildSelectionBar(provider, theme)
            : _buildBottomNavBar(provider, theme),
      ),
    );
  }

  Widget _buildPermissionPrompt(ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.folder_off_outlined,
              size: 72,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              'Storage Permission Required',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Please allow storage access so the app can browse, copy, move, rename, and manage your files.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _checkPermission,
              icon: const Icon(Icons.lock_open),
              label: const Text('Grant Permission'),
            ),
          ],
        ),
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
          IconButton(
            icon: const Icon(Icons.flip),
            tooltip: 'Invert selection',
            onPressed: () => provider.invertSelection(),
          ),
        ],
      );
    }

    final pane = provider.activePane;
    final shizukuConnected = provider.shizukuStatus.connected;
    final disk = provider.diskSpace;
    final diskText = disk.totalBytes > 0
        ? 'Disk: ${FileUtils.formatDiskSize(disk.usedBytes)}/${FileUtils.formatDiskSize(disk.totalBytes)}'
        : '';
    final statsLine =
        'Folders: ${pane.folderCount}  Files: ${pane.fileCount}${diskText.isNotEmpty ? "  $diskText" : ""}';

    final isMtClassic = provider.themeStyle == AppThemeStyle.mtClassic;
    final subColor = isMtClassic
        ? Colors.white70
        : theme.colorScheme.onSurfaceVariant;

    return AppBar(
      titleSpacing: 0,
      title: InkWell(
        onTap: () => GoToPathDialog.show(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              pane.currentPath == '/' ? '/' : '${pane.currentPath}/',
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              statsLine,
              style: TextStyle(
                fontSize: 11,
                color: subColor,
                fontWeight: FontWeight.normal,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
      actions: [
        IconButton(
          visualDensity: VisualDensity.compact,
          icon: shizukuConnected
              ? const Icon(Icons.shield, color: Colors.greenAccent)
              : const Icon(Icons.shield_outlined),
          tooltip: shizukuConnected ? 'Shizuku Connected' : 'Shizuku Settings',
          onPressed: () => _showShizukuDialog(provider, theme),
        ),
        PopupMenuButton<String>(
          onSelected: (value) => _handleMenuAction(value, provider),
          itemBuilder: (_) => [
            const PopupMenuItem(
              value: 'search',
              child: ListTile(
                leading: Icon(Icons.search),
                title: Text('Search'),
                dense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
            const PopupMenuItem(
              value: 'sort',
              child: ListTile(
                leading: Icon(Icons.sort),
                title: Text('Sort by...'),
                dense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
            const PopupMenuItem(
              value: 'path_transfer',
              child: ListTile(
                leading: Icon(Icons.send_to_mobile_outlined),
                title: Text('Copy / Move by Path'),
                dense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
            const PopupMenuItem(
              value: 'goto',
              child: ListTile(
                leading: Icon(Icons.edit_location_alt_outlined),
                title: Text('Go to Path'),
                dense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
            CheckedPopupMenuItem<String>(
              value: 'dual_pane',
              checked: provider.isDualPane,
              child: const Text('Dual-Pane Mode'),
            ),
            CheckedPopupMenuItem<String>(
              value: 'hidden',
              checked: provider.showHiddenFiles,
              child: const Text('Show hidden files'),
            ),
            PopupMenuItem(
              value: 'bookmark',
              child: ListTile(
                leading: Icon(
                  provider.isBookmarked(pane.currentPath)
                      ? Icons.bookmark
                      : Icons.bookmark_border,
                ),
                title: Text(
                  provider.isBookmarked(pane.currentPath)
                      ? 'Remove Bookmark'
                      : 'Bookmark Folder',
                ),
                dense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
            const PopupMenuItem(
              value: 'select_all',
              child: ListTile(
                leading: Icon(Icons.select_all),
                title: Text('Select All'),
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

  void _handleMenuAction(String value, FileManagerProvider provider) {
    switch (value) {
      case 'search':
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ChangeNotifierProvider.value(
              value: provider,
              child: const SearchScreen(),
            ),
          ),
        );
        break;
      case 'sort':
        SortDialog.show(context);
        break;
      case 'path_transfer':
        PathTransferDialog.show(context);
        break;
      case 'goto':
        GoToPathDialog.show(context);
        break;
      case 'dual_pane':
        provider.toggleDualPane();
        break;
      case 'hidden':
        provider.toggleHiddenFiles();
        break;
      case 'bookmark':
        provider.toggleBookmarkCurrent();
        break;
      case 'select_all':
        provider.selectAll();
        break;
      case 'refresh':
        provider.reloadBothPanes();
        break;
    }
  }

  Widget _buildBottomNavBar(FileManagerProvider provider, ThemeData theme) {
    final pane = provider.activePane;
    final isMtClassic = provider.themeStyle == AppThemeStyle.mtClassic;
    final bgColor = isMtClassic
        ? const Color(0xFFF6F6F6)
        : theme.colorScheme.surfaceContainerHigh;
    final activeIconColor = isMtClassic
        ? const Color(0xFF2B2B2B)
        : theme.colorScheme.onSurface;
    final disabledColor = activeIconColor.withOpacity(0.28);

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        border: Border(top: BorderSide(color: theme.dividerColor, width: 0.7)),
      ),
      child: SafeArea(
        child: SizedBox(
          height: 50,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              IconButton(
                icon: Icon(
                  Icons.chevron_left,
                  size: 28,
                  color: pane.canGoBackHistory
                      ? activeIconColor
                      : disabledColor,
                ),
                tooltip: 'Back',
                onPressed: pane.canGoBackHistory
                    ? () => provider.goBackHistory(pane: pane)
                    : null,
              ),
              IconButton(
                icon: Icon(
                  Icons.chevron_right,
                  size: 28,
                  color: pane.canGoForwardHistory
                      ? activeIconColor
                      : disabledColor,
                ),
                tooltip: 'Forward',
                onPressed: pane.canGoForwardHistory
                    ? () => provider.goForwardHistory(pane: pane)
                    : null,
              ),
              IconButton(
                icon: Icon(Icons.add, size: 26, color: activeIconColor),
                tooltip: 'Create / Paste / Path Transfer',
                onPressed: () => _showCreateMenu(provider, theme),
              ),
              IconButton(
                icon: Icon(
                  Icons.compare_arrows,
                  size: 25,
                  color: activeIconColor,
                ),
                tooltip: 'Dual-Pane Tools',
                onPressed: () => _showDualPaneToolsMenu(provider, theme),
              ),
              IconButton(
                icon: Icon(
                  Icons.arrow_upward,
                  size: 23,
                  color: pane.canGoUp ? activeIconColor : disabledColor,
                ),
                tooltip: 'Parent Folder',
                onPressed: pane.canGoUp
                    ? () => provider.goUpPane(pane: pane)
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showCreateMenu(FileManagerProvider provider, ThemeData theme) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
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
            if (provider.hasClipboard)
              ListTile(
                leading: const Icon(Icons.paste),
                title: Text(
                  provider.clipboardOperation == ClipboardOperation.copy
                      ? 'Paste ${provider.clipboardItems.length} item(s) (Copy)'
                      : 'Paste ${provider.clipboardItems.length} item(s) (Move)',
                ),
                onTap: () async {
                  Navigator.pop(ctx);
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
              ),
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: const Text('New Folder'),
              onTap: () async {
                Navigator.pop(ctx);
                final name = await NewFolderDialog.show(context);
                if (name != null) {
                  final ok = await provider.createNewFolder(name);
                  if (!ok && mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          provider.error ?? 'Could not create folder',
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
              leading: const Icon(Icons.note_add_outlined),
              title: const Text('New File'),
              onTap: () async {
                Navigator.pop(ctx);
                final res = await NewFileDialog.show(context);
                if (res != null) {
                  final entry = await provider.createNewFile(res.name);
                  if (entry != null && res.openInEditor && mounted) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ChangeNotifierProvider.value(
                          value: provider,
                          child: TextEditorScreen(
                            entry: entry,
                            initialEditMode: true,
                          ),
                        ),
                      ),
                    );
                  } else if (entry == null && mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          provider.error ?? 'Could not create file',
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
              leading: const Icon(Icons.send_to_mobile_outlined),
              title: const Text('Copy / Move by Path'),
              onTap: () {
                Navigator.pop(ctx);
                PathTransferDialog.show(context);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showDualPaneToolsMenu(FileManagerProvider provider, ThemeData theme) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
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
            ListTile(
              leading: const Icon(Icons.sync_alt),
              title: const Text('Sync Other Pane to Active Folder'),
              subtitle: Text(provider.activePane.currentPath),
              onTap: () {
                Navigator.pop(ctx);
                provider.syncOtherPaneToActive();
              },
            ),
            ListTile(
              leading: const Icon(Icons.swap_horiz),
              title: const Text('Swap Left ↔ Right Panes'),
              onTap: () {
                Navigator.pop(ctx);
                provider.swapPanes();
              },
            ),
            ListTile(
              leading: Icon(
                provider.isDualPane ? Icons.crop_square : Icons.view_column,
              ),
              title: Text(
                provider.isDualPane
                    ? 'Switch to Single-Pane'
                    : 'Switch to Dual-Pane',
              ),
              onTap: () {
                Navigator.pop(ctx);
                provider.toggleDualPane();
              },
            ),
            ListTile(
              leading: Icon(
                provider.compareHighlight
                    ? Icons.difference
                    : Icons.difference_outlined,
                color: provider.compareHighlight ? Colors.amber : null,
              ),
              title: Text(
                provider.compareHighlight
                    ? 'Disable Compare Panes'
                    : 'Compare Panes (Highlight Diffs)',
              ),
              onTap: () {
                Navigator.pop(ctx);
                provider.toggleCompareHighlight();
              },
            ),
            ListTile(
              leading: Icon(
                provider.isBookmarked(provider.activePane.currentPath)
                    ? Icons.bookmark
                    : Icons.bookmark_add_outlined,
              ),
              title: Text(
                provider.isBookmarked(provider.activePane.currentPath)
                    ? 'Remove Current Bookmark'
                    : 'Bookmark Current Folder',
              ),
              onTap: () {
                Navigator.pop(ctx);
                provider.toggleBookmarkCurrent();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectionBar(FileManagerProvider provider, ThemeData theme) {
    final dual = provider.isDualPane;
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        border: Border(top: BorderSide(color: theme.dividerColor, width: 0.7)),
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _buildBottomAction(
                icon: Icons.copy,
                label: dual ? 'Copy →' : 'Copy',
                onTap: () async {
                  final paths = provider.selectedPaths.toList();
                  if (dual) {
                    final res = await provider.transferToOtherPane(
                      sourcePaths: paths,
                      operation: ClipboardOperation.copy,
                    );
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            res.hasError
                                ? res.errorMessage!
                                : 'Copied ${res.successCount} item(s) to other pane',
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  } else {
                    await provider.copyItems(paths);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('${paths.length} item(s) copied'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  }
                },
                theme: theme,
              ),
              _buildBottomAction(
                icon: Icons.drive_file_move_outline,
                label: dual ? 'Move →' : 'Move',
                onTap: () async {
                  final paths = provider.selectedPaths.toList();
                  if (dual) {
                    final res = await provider.transferToOtherPane(
                      sourcePaths: paths,
                      operation: ClipboardOperation.move,
                    );
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            res.hasError
                                ? res.errorMessage!
                                : 'Moved ${res.successCount} item(s) to other pane',
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  } else {
                    await provider.moveItems(paths);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            '${paths.length} item(s) marked for move',
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  }
                },
                theme: theme,
              ),
              _buildBottomAction(
                icon: Icons.send_to_mobile_outlined,
                label: 'To Path',
                onTap: () {
                  PathTransferDialog.show(
                    context,
                    sourcePaths: provider.selectedPaths.toList(),
                  );
                },
                theme: theme,
              ),
              _buildBottomAction(
                icon: Icons.folder_zip_outlined,
                label: 'ZIP',
                onTap: () {
                  ZipCompressDialog.show(
                    context,
                    provider.selectedPaths.toList(),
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
                    if (provider.error != null && mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(provider.error!),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                      provider.clearError();
                    }
                  }
                },
                theme: theme,
              ),
              _buildBottomAction(
                icon: Icons.more_horiz,
                label: 'More',
                onTap: () => _showMoreSelectionOptions(provider, theme),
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
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 21, color: color),
            const SizedBox(height: 3),
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }

  void _showMoreSelectionOptions(
    FileManagerProvider provider,
    ThemeData theme,
  ) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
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
                  final currentName = FileUtils.getFileName(path);
                  final newName = await RenameDialog.show(context, currentName);
                  if (newName != null && newName != currentName && mounted) {
                    final success = await provider.renameItem(path, newName);
                    if (!success && mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(provider.error ?? 'Rename failed'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                      provider.clearError();
                    }
                  }
                },
              ),
            if (provider.selectedCount > 1)
              ListTile(
                leading: const Icon(Icons.drive_file_rename_outline),
                title: Text('Batch Rename (${provider.selectedCount})'),
                onTap: () {
                  Navigator.pop(ctx);
                  BatchRenameDialog.show(
                    context,
                    provider.selectedPaths.toList(),
                  );
                },
              ),
            if (provider.selectedCount == 1)
              ListTile(
                leading: const Icon(Icons.apps),
                title: const Text('All File Actions (Edit / Hex / Share...)'),
                onTap: () {
                  Navigator.pop(ctx);
                  final p = provider.selectedPaths.first;
                  final match = provider.items.where((e) => e.path == p);
                  if (match.isNotEmpty) {
                    FileOptionsDialog.show(
                      context,
                      match.first,
                      pane: provider.activePane,
                    );
                  }
                },
              ),
            if (provider.selectedCount == 1)
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('Properties & Checksums'),
                onTap: () {
                  Navigator.pop(ctx);
                  final p = provider.selectedPaths.first;
                  final match = provider.items.where((e) => e.path == p);
                  if (match.isNotEmpty) {
                    FilePropertiesDialog.show(context, match.first);
                  }
                },
              ),
            ListTile(
              leading: const Icon(Icons.copy_all),
              title: const Text('Copy to Clipboard (for Paste)'),
              onTap: () async {
                Navigator.pop(ctx);
                await provider.copyItems(provider.selectedPaths.toList());
              },
            ),
            ListTile(
              leading: const Icon(Icons.select_all),
              title: const Text('Select All'),
              onTap: () {
                Navigator.pop(ctx);
                provider.selectAll();
              },
            ),
            ListTile(
              leading: const Icon(Icons.deselect),
              title: const Text('Deselect All'),
              onTap: () {
                Navigator.pop(ctx);
                provider.clearSelection();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDrawer(FileManagerProvider provider, ThemeData theme) {
    final disk = provider.diskSpace;
    final usedRatio = disk.totalBytes > 0
        ? (disk.usedBytes / disk.totalBytes).clamp(0.0, 1.0)
        : 0.0;
    final storages = FileUtils.getStoragePaths();

    return Drawer(
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              color: const Color(0xFF2B2B2B),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.folder_copy,
                        color: Colors.white,
                        size: 28,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'File Manager Pro',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Icon(
                        provider.shizukuStatus.connected
                            ? Icons.shield
                            : Icons.shield_outlined,
                        color: provider.shizukuStatus.connected
                            ? Colors.greenAccent
                            : Colors.white70,
                        size: 20,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (disk.totalBytes > 0) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: usedRatio,
                        minHeight: 6,
                        backgroundColor: Colors.white24,
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          Colors.lightBlueAccent,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Storage: ${FileUtils.formatDiskSize(disk.usedBytes)} / ${FileUtils.formatDiskSize(disk.totalBytes)} (${FileUtils.formatDiskSize(disk.freeBytes)} free)',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(
                'Storage',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            ...storages.map((s) {
              final isPrimary = s == provider.homePath;
              return ListTile(
                dense: true,
                leading: Icon(isPrimary ? Icons.phone_android : Icons.sd_card),
                title: Text(
                  isPrimary ? 'Internal Storage' : FileUtils.getFileName(s),
                ),
                subtitle: Text(s, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () {
                  Navigator.pop(context);
                  provider.navigateTo(s);
                },
              );
            }),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 8, 4),
              child: Row(
                children: [
                  Text(
                    'Bookmarks',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => provider.toggleBookmarkCurrent(),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add Here'),
                  ),
                ],
              ),
            ),
            ...provider.bookmarks.map((bm) {
              return ListTile(
                dense: true,
                leading: const Icon(Icons.bookmark_outline),
                title: Text(bm.name),
                subtitle: Text(
                  bm.path,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: () => provider.removeBookmark(bm.path),
                ),
                onTap: () {
                  Navigator.pop(context);
                  provider.navigateToCustomPath(bm.path);
                },
              );
            }),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
              child: Text(
                'Tools & Layout',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            ListTile(
              dense: true,
              leading: Icon(
                Icons.shield,
                color: provider.shizukuStatus.connected ? Colors.green : null,
              ),
              title: const Text('Shizuku Deep Access'),
              subtitle: Text(
                provider.shizukuStatus.connected
                    ? 'Connected (UID ${provider.shizukuStatus.uid})'
                    : provider.shizukuStatus.running
                    ? 'Running — tap to connect'
                    : 'Not running',
              ),
              onTap: () {
                Navigator.pop(context);
                _showShizukuDialog(provider, theme);
              },
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.send_to_mobile_outlined),
              title: const Text('Copy / Move by Path'),
              onTap: () {
                Navigator.pop(context);
                PathTransferDialog.show(context);
              },
            ),
            SwitchListTile(
              dense: true,
              secondary: const Icon(Icons.view_column_outlined),
              title: const Text('Dual-Pane Mode'),
              value: provider.isDualPane,
              onChanged: (_) => provider.toggleDualPane(),
            ),
            SwitchListTile(
              dense: true,
              secondary: const Icon(Icons.visibility_outlined),
              title: const Text('Show Hidden Files'),
              value: provider.showHiddenFiles,
              onChanged: (_) => provider.toggleHiddenFiles(),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: SegmentedButton<AppThemeStyle>(
                segments: const [
                  ButtonSegment(
                    value: AppThemeStyle.mtClassic,
                    label: Text('Classic'),
                  ),
                  ButtonSegment(
                    value: AppThemeStyle.light,
                    label: Text('Light'),
                  ),
                  ButtonSegment(value: AppThemeStyle.dark, label: Text('Dark')),
                ],
                selected: {provider.themeStyle},
                onSelectionChanged: (s) => provider.setThemeStyle(s.first),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showShizukuDialog(FileManagerProvider provider, ThemeData theme) {
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final status = context.watch<FileManagerProvider>().shizukuStatus;
            return AlertDialog(
              icon: status.connected
                  ? const Icon(Icons.shield, color: Colors.green)
                  : Icon(
                      Icons.shield_outlined,
                      color: theme.colorScheme.primary,
                    ),
              title: const Text('Shizuku Deep Access'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _statusRow('Shizuku Installed', status.installed),
                  _statusRow('Shizuku Running', status.running),
                  _statusRow('Permission Granted', status.permitted),
                  _statusRow('Bridge Connected', status.connected),
                  if (status.connected)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Running with UID ${status.uid}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.green,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Text(
                    'Shizuku lets non-root Android 9–17 phones browse, copy, move, rename, zip, and edit files inside Android/data and Android/obb.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              actions: [
                if (!status.running)
                  TextButton(
                    onPressed: () {
                      PrivilegedFsService.openShizukuApp();
                    },
                    child: Text(
                      status.installed ? 'Open Shizuku' : 'Get Shizuku',
                    ),
                  ),
                if (status.running && !status.connected)
                  FilledButton(
                    onPressed: () async {
                      await provider.connectShizuku();
                      if (ctx.mounted) {
                        setDialogState(() {});
                      }
                    },
                    child: const Text('Connect'),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _statusRow(String label, bool ok) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle : Icons.cancel_outlined,
            size: 18,
            color: ok ? Colors.green : Colors.grey,
          ),
          const SizedBox(width: 8),
          Text(label),
        ],
      ),
    );
  }
}
