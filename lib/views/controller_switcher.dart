import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prism_ui/icons/icons.dart' as prism;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../state.dart';
import '../ui/icons/app_glyphs.dart';
import '../ui/theme_tokens.dart';

/// One saved profile list for the desktop sidebar and the compact mobile header.
class ControllerSwitcher extends ConsumerWidget {
  const ControllerSwitcher({
    super.key,
    required this.manage,
    this.compact = false,
    this.logoAsset,
  });
  final VoidCallback manage;
  final bool compact;
  final ThemeAsset? logoAsset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profiles = ref.watch(controllersProvider);
    final entry = profiles.entries[profiles.selected];
    final scheme = prism.Theme.of(context).colorScheme;
    final active = ref.watch(onlineClientProvider) != null;
    final logoUrl =
        logoAsset?.resolve(scheme.brightness) ??
        Uri.base.resolve('favicon.png').toString();
    final mark = Stack(
      clipBehavior: Clip.none,
      children: [
        Image.network(
          logoUrl,
          width: 28,
          height: 28,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => Image.network(
            Uri.base.resolve('favicon.png').toString(),
            width: 28,
            height: 28,
            excludeFromSemantics: true,
          ),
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
      padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 8, vertical: 6),
      child: prism.PopupAnchor(
        targetBuilder: (open) => Semantics(
          button: true,
          label: '切换后端',
          onTap: open,
          child: Tooltip(
            message: '切换后端',
            child: compact
                ? prism.Card(
                    radius: prism.AppCorner.lg,
                    fill: Colors.transparent,
                    onPressed: open,
                    child: SizedBox.square(
                      dimension: 40,
                      child: Center(child: mark),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) => prism.Card(
                      radius: prism.AppCorner.lg,
                      fill: prism.SurfaceLevel.card.colorOf(scheme),
                      onPressed: open,
                      padding: EdgeInsets.symmetric(
                        horizontal: constraints.maxWidth < 150 ? 0 : 10,
                      ),
                      child: constraints.maxWidth < 150
                          ? Center(child: mark)
                          : Row(
                              spacing: 8,
                              children: [
                                mark,
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        entry.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: prism.AppTextStyle.subheadline
                                            .of(context, emphasized: true),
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
        popupBuilder: (_) => prism.PopupMenu(
          items: [
            for (final (i, item) in profiles.entries.indexed)
              prism.PopupMenuItem(
                label: item.name,
                detail: item.address,
                checked: i == profiles.selected,
                glyph: i == profiles.selected
                    ? AppGlyphs.checkCircle
                    : AppGlyphs.link,
                onPressed: () {
                  if (i != profiles.selected) {
                    ref.read(controllersProvider.notifier).select(i);
                  }
                },
              ),
            prism.PopupMenuItem(
              label: '管理后端…',
              glyph: AppGlyphs.settings,
              section: const prism.PopupMenuSection(),
              onPressed: manage,
            ),
          ],
        ),
      ),
    );
  }
}
