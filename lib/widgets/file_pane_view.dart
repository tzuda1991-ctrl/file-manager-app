import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/file_entry.dart';
import '../models/pane_state.dart';
import '../providers/file_manager_provider.dart';
import '../services/privileged_fs_service.dart';
import '../utils/file_utils.dart';
import 'file_list_item.dart';
import 'go_to_path_dialog.dart';

class FilePaneView extends StatefulWidget {
  final PaneState pane;
  final bool isActive;
  final bool isDualPane;

  const FilePaneView({
    super.key,
    required this.pane,
    required this.isActive,
    required this.isDualPane,
  });

  @override
  State<FilePaneView> createState() => _FilePaneViewState();
}

class _FilePaneViewState extends State<FilePaneView> {
  final _subPkgController = TextEditingController();

  @override
  void dispose() {
    _subPkgController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FileManagerProvider>();
    final theme = Theme.of(context);
    final pane = widget.pane;
    final compact = widget.isDualPane;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => provider.setActivePane(pane.id),
      child: Column(
        children: [
          // Active pane accent indicator + mini path bar
          Container(
            height: 2,
            color: widget.isActive
                ? theme.colorScheme.primary
                : Colors.transparent,
          ),
          if (widget.isDualPane)
            InkWell(
              onTap: () {
                if (widget.isActive) {
                  GoToPathDialog.show(context);
                } else {
                  provider.setActivePane(pane.id);
                }
              },
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                color: widget.isActive
                    ? theme.colorScheme.primaryContainer.withOpacity(0.35)
                    : theme.colorScheme.surfaceContainerLow,
                child: Row(
                  children: [
                    if (pane.currentSource != AccessSource.local)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Icon(
                          pane.currentSource == AccessSource.shizuku
                              ? Icons.shield
                              : Icons.folder_shared,
                          size: 13,
                          color: Colors.green,
                        ),
                      ),
                    Expanded(
                      child: Text(
                        pane.currentPath,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: widget.isActive
                              ? FontWeight.w700
                              : FontWeight.normal,
                          color: widget.isActive
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(child: _buildBody(context, provider, theme, pane, compact)),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    FileManagerProvider provider,
    ThemeData theme,
    PaneState pane,
    bool compact,
  ) {
    if (pane.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (pane.needsPrivilegedAccess) {
      return _buildRestrictedView(context, provider, theme, pane, compact);
    }

    if (pane.error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                color: theme.colorScheme.error,
                size: 36,
              ),
              const SizedBox(height: 8),
              Text(
                pane.error!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                children: [
                  if (pane.canGoUp)
                    FilledButton.tonal(
                      onPressed: () => provider.goUpPane(pane: pane),
                      child: const Text('Up ..'),
                    ),
                  OutlinedButton(
                    onPressed: () => provider.loadPane(pane),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final hasParentRow = pane.canGoUp;
    final totalCount = pane.items.length + (hasParentRow ? 1 : 0);

    return RefreshIndicator(
      onRefresh: () => provider.loadPane(pane),
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 16),
        itemCount: totalCount,
        itemBuilder: (context, index) {
          if (hasParentRow && index == 0) {
            return _buildParentRow(context, provider, theme, pane, compact);
          }
          final entity = pane.items[index - (hasParentRow ? 1 : 0)];
          return FileListItem(entity: entity, pane: pane, compact: compact);
        },
      ),
    );
  }

  Widget _buildParentRow(
    BuildContext context,
    FileManagerProvider provider,
    ThemeData theme,
    PaneState pane,
    bool compact,
  ) {
    final isMtClassic = provider.themeStyle == AppThemeStyle.mtClassic;
    return InkWell(
      onTap: () {
        provider.setActivePane(pane.id);
        provider.goUpPane(pane: pane);
      },
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 14,
          vertical: compact ? 8 : 10,
        ),
        child: Row(
          children: [
            Container(
              width: compact ? 34 : 42,
              height: compact ? 34 : 42,
              decoration: BoxDecoration(
                color: isMtClassic
                    ? const Color(0xFF2B2B2B)
                    : theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(compact ? 6 : 10),
              ),
              child: Icon(
                Icons.folder,
                color: isMtClassic ? Colors.white : theme.colorScheme.primary,
                size: compact ? 20 : 24,
              ),
            ),
            SizedBox(width: compact ? 8 : 12),
            Text(
              '..',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
                fontSize: compact ? 14 : 15,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRestrictedView(
    BuildContext context,
    FileManagerProvider provider,
    ThemeData theme,
    PaneState pane,
    bool compact,
  ) {
    final shizuku = provider.shizukuStatus;
    final normPath = FileUtils.normalizePath(pane.currentPath);
    final isAndroidDataOrObbRoot =
        normPath.endsWith('/Android/data') || normPath.endsWith('/Android/obb');

    if (shizuku.connected) {
      return SingleChildScrollView(
        padding: EdgeInsets.all(compact ? 10 : 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (pane.canGoUp)
              _buildParentRow(context, provider, theme, pane, compact),
            Card(
              color: theme.colorScheme.errorContainer.withOpacity(0.55),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.gpp_bad_outlined,
                          color: theme.colorScheme.error,
                          size: 20,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Blocked by Android OS',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Shizuku Connected (UID ${shizuku.uid})',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: Colors.green,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (pane.error != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surface,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: SelectableText(
                          pane.error!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFamily: 'monospace',
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (pane.canGoUp)
                          FilledButton.tonal(
                            onPressed: () => provider.goUpPane(pane: pane),
                            child: const Text('Back ..'),
                          ),
                        OutlinedButton(
                          onPressed: () => provider.loadPane(pane),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      padding: EdgeInsets.all(compact ? 10 : 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (pane.canGoUp)
            _buildParentRow(context, provider, theme, pane, compact),
          Card(
            color: theme.colorScheme.primaryContainer.withOpacity(0.35),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Restricted Folder',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    shizuku.running
                        ? 'Shizuku is running. Connect to unlock.'
                        : 'Use Shizuku (Android 9–17) or SAF Picker.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (shizuku.running)
                        FilledButton(
                          onPressed: () => provider.connectShizuku(),
                          child: const Text('Connect Shizuku'),
                        )
                      else
                        FilledButton(
                          onPressed: () => PrivilegedFsService.openShizukuApp(),
                          child: Text(
                            shizuku.installed ? 'Open Shizuku' : 'Get Shizuku',
                          ),
                        ),
                      OutlinedButton(
                        onPressed: () =>
                            provider.requestSafForCurrentOrPath(null, pane),
                        child: const Text('SAF Picker'),
                      ),
                    ],
                  ),
                  if (isAndroidDataOrObbRoot) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _subPkgController,
                            decoration: const InputDecoration(
                              hintText: 'com.package...',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        FilledButton.tonal(
                          onPressed: () async {
                            final pkg = _subPkgController.text.trim();
                            if (pkg.isEmpty) return;
                            final sub = FileUtils.joinPath(normPath, pkg);
                            await provider.navigateTo(sub, pane: pane);
                            if (mounted &&
                                pane.needsPrivilegedAccess &&
                                !provider.shizukuStatus.connected) {
                              await provider.requestSafForCurrentOrPath(
                                sub,
                                pane,
                              );
                            }
                          },
                          child: const Text('Go'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
