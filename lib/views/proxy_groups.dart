import 'package:material_ui/material_ui.dart';
import 'package:prism_ui/icons/icons.dart' as prism;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../api/mihomo.dart';
import '../ui/delay_color.dart';
import '../ui/icons/app_glyphs.dart';
import 'common.dart';
import 'filtering.dart';

export 'filtering.dart' show hasHiddenProxyGroups, orderedProxyGroups;

class ProxyGroups extends StatefulWidget {
  const ProxyGroups({
    super.key,
    required this.entries,
    required this.groups,
    required this.terms,
    required this.memberSliver,
    this.delayOf,
    this.onTestGroup,
    this.isTestingGroup,
    this.onUnfixGroup,
  });
  final Json entries;
  final List<String> groups, terms;
  final Widget Function(String) memberSliver;
  final int? Function(String group)? delayOf;
  final void Function(String group)? onTestGroup;
  final bool Function(String group)? isTestingGroup;
  final void Function(String group)? onUnfixGroup;

  @override
  State<ProxyGroups> createState() => _ProxyGroupsState();
}

class _ProxyGroupsState extends State<ProxyGroups> {
  String? _expanded;
  final _closedMatches = <String>{};

  @override
  void didUpdateWidget(ProxyGroups old) {
    super.didUpdateWidget(old);
    if (!identical(old.terms, widget.terms)) _closedMatches.clear();
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries, terms = widget.terms;
    final groups = widget.groups;
    final scheme = prism.Theme.of(context).colorScheme;
    bool forced(String n) =>
        terms.isNotEmpty &&
        !proxyMatch(n, terms) &&
        !_closedMatches.contains(n);
    bool open(String n) => _expanded == n || forced(n);
    void toggle(String n) => setState(() {
      if (open(n)) {
        _closedMatches.add(n);
        if (_expanded == n) _expanded = null;
      } else {
        _closedMatches.remove(n);
        _expanded = n;
      }
    });
    return LayoutBuilder(
      builder: (context, size) {
        final columns = size.maxWidth >= 610 && terms.isEmpty ? 2 : 1;
        final rowHeight =
            68.0 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 2);
        return groups.isEmpty
            ? const PageMessage('没有匹配的代理组')
            : CustomScrollView(
                slivers: [
                  for (var i = 0; i < groups.length; i += columns) ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                        child: SizedBox(
                          height: rowHeight,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 12,
                            children: [
                              for (final n in groups.skip(i).take(columns))
                                Expanded(
                                  child: _GroupHeader(
                                    name: n,
                                    entries: entries,
                                    details: entries[n] as Json,
                                    delay: widget.delayOf?.call(n),
                                    expanded: open(n),
                                    toggle: () => toggle(n),
                                    testing:
                                        widget.isTestingGroup?.call(n) ?? false,
                                    onTest:
                                        widget.onTestGroup != null &&
                                            entries[n]['type'] != 'Relay'
                                        ? () => widget.onTestGroup!(n)
                                        : null,
                                    onUnfix:
                                        widget.onUnfixGroup != null &&
                                            '${entries[n]['fixed'] ?? ''}'
                                                .isNotEmpty
                                        ? () => widget.onUnfixGroup!(n)
                                        : null,
                                  ),
                                ),
                              if (columns == 2 && i + 1 == groups.length)
                                const Spacer(),
                            ],
                          ),
                        ),
                      ),
                    ),
                    for (final n in groups.skip(i).take(columns))
                      if (open(n)) ...[
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 12, 6),
                            child: Row(
                              spacing: 8,
                              children: [
                                Container(
                                  width: 3,
                                  height: 14,
                                  decoration: BoxDecoration(
                                    color: scheme.primary,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                                Flexible(
                                  child: Text(
                                    n,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: prism.AppTextStyle.footnote
                                        .of(context, emphasized: true)
                                        .copyWith(color: scheme.primary),
                                  ),
                                ),
                                Text(
                                  '${(entries[n]['all'] as List).length} 个节点',
                                  style: prism.AppTextStyle.caption1
                                      .of(context)
                                      .copyWith(color: scheme.onSurfaceVariant),
                                ),
                                const Spacer(),
                                prism.TextButton(
                                  onPressed: () => toggle(n),
                                  style: prism.ButtonStyle(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    foregroundColor: WidgetStatePropertyAll(
                                      scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  child: const Text('收起'),
                                ),
                              ],
                            ),
                          ),
                        ),
                        widget.memberSliver(n),
                      ],
                  ],
                ],
              );
      },
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.name,
    required this.entries,
    required this.details,
    required this.expanded,
    required this.toggle,
    this.delay,
    this.testing = false,
    this.onTest,
    this.onUnfix,
  });
  final String name;
  final Json entries;
  final Json details;
  final bool expanded;
  final VoidCallback toggle;
  final int? delay;
  final bool testing;
  final VoidCallback? onTest;
  final VoidCallback? onUnfix;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final chain = resolveProxyChain(entries, name);
    final now = details['now'] as String? ?? '';
    final count = (details['all'] as List).length;
    final subtitle = chain.length > 1
        ? chain.join(' → ')
        : now.isEmpty
        ? '$count 个成员'
        : now;
    final semanticSubtitle = now.isEmpty ? '$count 个成员' : now;
    final type = details['type'] as String? ?? '';
    final iconUrl = details['icon'] as String? ?? '';
    final inset = prism.SurfaceLevel.block.colorOf(scheme);
    final initial = Text(
      name.characters.take(1).toString().toUpperCase(),
      style: prism.AppTextStyle.callout
          .of(context, emphasized: true)
          .copyWith(color: expanded ? scheme.primary : scheme.onSurface),
    );
    final hasNetworkIcon =
        iconUrl.startsWith('http://') || iconUrl.startsWith('https://');
    final shape = prism.AppShape.all(prism.AppCorner.xl).copyWith(
      side: expanded
          ? BorderSide(color: scheme.primary, width: 1.5)
          : BorderSide.none,
    );
    final delayText = testing
        ? '测速中'
        : delay == null
        ? '测速'
        : delay! < 0
        ? '超时'
        : '$delay ms';
    final delayForeground = testing
        ? scheme.primary
        : delay == null
        ? scheme.primary
        : scheme.delayColor(delay) ?? scheme.onSurfaceVariant;

    return prism.Card(
      shape: shape,
      fill: prism.SurfaceLevel.card.colorOf(scheme),
      isSelected: expanded,
      onPressed: toggle,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              expanded: expanded,
              label: '$name，$semanticSubtitle，$type',
              onTap: toggle,
              excludeSemantics: true,
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    clipBehavior: Clip.antiAlias,
                    decoration: ShapeDecoration(
                      color: expanded ? scheme.primaryContainer : inset,
                      shape: prism.AppShape.all(14),
                    ),
                    child: hasNetworkIcon
                        ? Image.network(
                            iconUrl,
                            width: 26,
                            height: 26,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => initial,
                          )
                        : initial,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Tooltip(
                      message: '$name ($type)\n$subtitle · $count 个节点',
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            spacing: 6,
                            children: [
                              Flexible(
                                child: Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: prism.AppTextStyle.callout
                                      .of(context, emphasized: true)
                                      .copyWith(color: scheme.onSurface),
                                ),
                              ),
                              if (type.isNotEmpty)
                                prism.TonalChip(
                                  label: type,
                                  color: inset,
                                  foregroundColor: scheme.onSurfaceVariant,
                                ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: prism.AppTextStyle.caption1
                                .of(context, emphasized: true)
                                .copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          if (onUnfix != null)
            prism.IconButton(
              tooltip: '恢复自动选择',
              onPressed: onUnfix,
              icon: prism.GlyphIcon(
                prism.Glyphs.pin,
                size: 16,
                color: scheme.primary,
              ),
            ),
          if (onTest != null)
            Semantics(
              button: true,
              label: testing ? '测速中…' : '整组测速',
              excludeSemantics: true,
              child: Tooltip(
                message: '整组测速',
                child: prism.Card(
                  shape: prism.AppShape.full,
                  fill: inset,
                  onPressed: testing ? null : onTest,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      if (testing)
                        const prism.ActivityIndicator(size: 13)
                      else
                        prism.GlyphIcon(
                          AppGlyphs.speed,
                          size: 14,
                          color: delayForeground,
                        ),
                      Text(
                        delayText,
                        style: prism.AppTextStyle.caption1
                            .of(context, emphasized: true)
                            .toTabular
                            .copyWith(color: delayForeground),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(width: 6),
          ExcludeSemantics(
            child: Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: expanded ? scheme.primaryContainer : inset,
                shape: BoxShape.circle,
              ),
              child: AnimatedRotation(
                turns: expanded ? 0.5 : 0,
                duration: const Duration(milliseconds: 180),
                child: prism.GlyphIcon(
                  prism.Glyphs.caretDown,
                  size: 14,
                  fill: 1,
                  color: expanded ? scheme.primary : scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
