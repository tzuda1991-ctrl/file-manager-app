import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/file_manager_provider.dart';
import 'go_to_path_dialog.dart';

class PathBreadcrumb extends StatefulWidget {
  const PathBreadcrumb({super.key});

  @override
  State<PathBreadcrumb> createState() => _PathBreadcrumbState();
}

class _PathBreadcrumbState extends State<PathBreadcrumb> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FileManagerProvider>();
    final segments = provider.pathSegments;
    final theme = Theme.of(context);

    _scrollToEnd();

    return Container(
      height: 48,
      color: theme.colorScheme.surfaceContainerLow,
      child: Row(
        children: [
          InkWell(
            onTap: () => provider.goHome(),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Icon(
                Icons.phone_android,
                size: 20,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              scrollDirection: Axis.horizontal,
              itemCount: segments.length,
              itemBuilder: (context, index) {
                final isLast = index == segments.length - 1;
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant.withOpacity(
                        0.5,
                      ),
                    ),
                    InkWell(
                      onTap: isLast
                          ? null
                          : () => provider.navigateToSegment(index),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                        child: Text(
                          segments[index],
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: isLast
                                ? FontWeight.bold
                                : FontWeight.normal,
                            color: isLast
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          IconButton(
            icon: Icon(
              Icons.edit_location_alt_outlined,
              size: 20,
              color: theme.colorScheme.primary,
            ),
            tooltip: 'Enter path',
            onPressed: () => GoToPathDialog.show(context),
          ),
        ],
      ),
    );
  }
}
