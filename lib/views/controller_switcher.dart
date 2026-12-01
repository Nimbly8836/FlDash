import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../state.dart';

/// Shares the same selected controller (including its Secret) as Settings.
class ControllerSwitcher extends ConsumerWidget {
  const ControllerSwitcher({
    super.key,
    required this.manage,
    this.compact = false,
  });

  final VoidCallback manage;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profiles = ref.watch(controllersProvider);
    final current = profiles.entries[profiles.selected];
    return PopupMenuButton<int>(
      tooltip: '切换后端',
      onSelected: (value) {
        if (value < 0) {
          manage();
        } else if (value != profiles.selected) {
          ref.read(controllersProvider.notifier).select(value);
        }
      },
      itemBuilder: (_) => [
        for (final (i, entry) in profiles.entries.indexed)
          PopupMenuItem(
            value: i,
            child: Row(
              spacing: 8,
              children: [
                SizedBox(
                  width: 20,
                  child: i == profiles.selected
                      ? const Icon(Icons.check, size: 18)
                      : null,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        entry.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        entry.address,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem(value: -1, child: Text('管理后端…')),
      ],
      child: compact
          ? const SizedBox.square(
              dimension: 44,
              child: Icon(Icons.dns_outlined),
            )
          : LayoutBuilder(
              builder: (context, size) => size.maxWidth < 155
                  ? const Center(child: Icon(Icons.dns_outlined))
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        spacing: 8,
                        children: [
                          const Icon(Icons.dns_outlined, size: 20),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  current.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.labelLarge,
                                ),
                                Text(
                                  current.address,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.unfold_more, size: 18),
                        ],
                      ),
                    ),
            ),
    );
  }
}
