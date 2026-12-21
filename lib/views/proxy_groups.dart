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
            64.0 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 2);
        return groups.isEmpty
            ? const PageMessage('没有匹配的策略组')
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
                            spacing: 14,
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
                      if (open(n)) widget.memberSliver(n),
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
    final subtitle = chain.length > 1
        ? chain.join(' → ')
        : now.isEmpty
        ? '${(details['all'] as List).length} 个成员'
        : now;
    final semanticSubtitle = now.isEmpty
        ? '${(details['all'] as List).length} 个成员'
        : now;
    final type = details['type'] as String? ?? '';
    final iconUrl = details['icon'] as String? ?? '';
    final inset = prism.SurfaceLevel.block.colorOf(scheme);
    final initial = Text(
      name.characters.take(1).toString().toUpperCase(),
      style: prism.AppTextStyle.callout
          .of(context, emphasized: true)
          .copyWith(color: scheme.onSurface),
    );
    final hasNetworkIcon =
        iconUrl.startsWith('http://') || iconUrl.startsWith('https://');
    return prism.Card(
      radius: prism.AppCorner.xl,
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
                      color: inset,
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
                      message: '$name\n$subtitle',
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: prism.AppTextStyle.callout
                                .of(context, emphasized: true)
                                .copyWith(color: scheme.onSurface),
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
                  const SizedBox(width: 6),
                  if (delay != null) ...[
                    Text(
                      delay! < 0 ? '超时' : '$delay ms',
                      style: prism.AppTextStyle.caption1
                          .of(context, emphasized: true)
                          .toTabular
                          .copyWith(color: scheme.delayColor(delay)),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    type,
                    style: prism.AppTextStyle.caption1
                        .of(context, emphasized: true)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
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
            prism.IconButton(
              tooltip: testing ? '测速中…' : '整组测速',
              onPressed: testing ? null : onTest,
              icon: testing
                  ? const prism.ActivityIndicator(size: 16)
                  : prism.GlyphIcon(
                      AppGlyphs.speed,
                      size: 17,
                      color: scheme.primary,
                    ),
            ),
          const SizedBox(width: 2),
          ExcludeSemantics(
            child: Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: inset, shape: BoxShape.circle),
              child: AnimatedRotation(
                turns: expanded ? 0.5 : 0,
                duration: const Duration(milliseconds: 160),
                child: prism.GlyphIcon(
                  prism.Glyphs.caretDown,
                  size: 15,
                  fill: 1,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
