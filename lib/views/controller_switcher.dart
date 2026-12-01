import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:prism_ui/icons/icons.dart' as prism;

import '../state.dart';
import '../ui/icons/app_glyphs.dart';

/// One saved profile list for the desktop sidebar and the compact mobile header.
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
    final entry = profiles.entries[profiles.selected];
    final scheme = prism.Theme.of(context).colorScheme;
    final active = ref.watch(onlineClientProvider) != null;
    final mark = Stack(
      clipBehavior: Clip.none,
      children: [
        Image.network(
          Uri.base.resolve('favicon.png').toString(),
          width: 28,
          height: 28,
          excludeFromSemantics: true,
        ),
        Positioned(
          bottom: -1,
          right: -1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? scheme.primary : scheme.outline,
              border: Border.all(width: 2, color: scheme.surface),
            ),
            child: const SizedBox.square(dimension: 10),
          ),
        ),
      ],
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 4, vertical: 4),
      child: PopupMenuButton<int>(
        tooltip: '切换后端',
        shape: prism.AppShape.all(18),
        color: prism.SurfaceLevel.card.colorOf(scheme),
        onSelected: (index) {
          if (index == -1) {
            manage();
          } else if (index != profiles.selected) {
            ref.read(controllersProvider.notifier).select(index);
          }
        },
        itemBuilder: (_) => [
          for (final (i, item) in profiles.entries.indexed)
            PopupMenuItem(
              value: i,
              child: Row(
                spacing: 10,
                children: [
                  prism.GlyphIcon(
                    i == profiles.selected
                        ? AppGlyphs.checkCircle
                        : AppGlyphs.link,
                    size: 18,
                    color: i == profiles.selected
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: prism.AppTextStyle.subheadline.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                        Text(
                          item.address,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: prism.AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: scheme.onSurfaceVariant),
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
            ? SizedBox.square(dimension: 44, child: Center(child: mark))
            : LayoutBuilder(
                builder: (context, constraints) => DecoratedBox(
                  decoration: ShapeDecoration(
                    color: prism.SurfaceLevel.card.colorOf(scheme),
                    shape: prism.AppShape.all(16),
                  ),
                  child: constraints.maxWidth < 150
                      ? Center(child: mark)
                      : Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Row(
                            spacing: 8,
                            children: [
                              mark,
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      entry.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: prism.AppTextStyle.subheadline.of(
                                        context,
                                        emphasized: true,
                                      ),
                                    ),
                                    Text(
                                      entry.address,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: prism.AppTextStyle.caption1
                                          .of(context)
                                          .copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              const prism.GlyphIcon(
                                AppGlyphs.chevronDown,
                                size: 14,
                              ),
                            ],
                          ),
                        ),
                ),
              ),
      ),
    );
  }
}
