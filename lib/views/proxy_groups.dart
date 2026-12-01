import 'package:material_ui/material_ui.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:prism_ui/icons/icons.dart' as prism;

import '../api/mihomo.dart';
import 'common.dart';
import 'filtering.dart';

List<String> orderedProxyGroups(Json entries) {
  final groups = entries.entries
      .where((e) => e.value is Json && e.value['all'] is List)
      .map((e) => e.key)
      .toSet();
  final order = (entries['GLOBAL'] as Json?)?['all'] as List? ?? [];
  return <String>{
    ...order.whereType<String>().where(
      (n) => n != 'GLOBAL' && groups.contains(n),
    ),
    ...groups.where((n) => n != 'GLOBAL'),
    if (groups.contains('GLOBAL')) 'GLOBAL',
  }.toList();
}

class ProxyGroups extends StatefulWidget {
  const ProxyGroups({
    super.key,
    required this.entries,
    required this.terms,
    required this.memberSliver,
    required this.actions,
  });
  final Json entries;
  final List<String> terms;
  final Widget Function(String) memberSliver, actions;
  @override
  State<ProxyGroups> createState() => _ProxyGroupsState();
}

class _ProxyGroupsState extends State<ProxyGroups> {
  String? _expanded;
  final _closedMatches = <String>{};
  String _kind = '全部';
  @override
  void didUpdateWidget(ProxyGroups old) {
    super.didUpdateWidget(old);
    if (!identical(old.terms, widget.terms)) _closedMatches.clear();
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries, terms = widget.terms;
    final all = orderedProxyGroups(entries);
    List members(String n) => entries[n]['all'] as List;
    final kinds = {
      for (final n in all)
        n: members(n).any((m) => entries[m]?['all'] is List) ? '策略组' : '节点组',
    };
    final distinct = kinds.values.toSet().length > 1;
    final matched = all
        .where(
          (n) =>
              proxyMatch(n, terms) ||
              members(n).whereType<String>().any((m) => proxyMatch(m, terms)),
        )
        .toList();
    final groups = matched
        .where((n) => !distinct || _kind == '全部' || kinds[n] == _kind)
        .toList();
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
        return Column(
          children: [
            if (distinct)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
                child: Wrap(
                  spacing: 6,
                  children: [
                    for (final k in ['全部', '策略组', '节点组'])
                      ChoiceChip(
                        label: Text(
                          '$k ${k == '全部' ? matched.length : matched.where((n) => kinds[n] == k).length}',
                        ),
                        selected: _kind == k,
                        onSelected: (_) => setState(() => _kind = k),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: groups.isEmpty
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
                                  spacing: 14,
                                  children: [
                                    for (final n
                                        in groups.skip(i).take(columns))
                                      Expanded(
                                        child: _GroupHeader(
                                          name: n,
                                          details: entries[n] as Json,
                                          expanded: open(n),
                                          toggle: () => toggle(n),
                                          actions: open(n)
                                              ? widget.actions(n)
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
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.name,
    required this.details,
    required this.expanded,
    required this.toggle,
    this.actions,
  });
  final String name;
  final Json details;
  final bool expanded;
  final VoidCallback toggle;
  final Widget? actions;
  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final now = details['now'] as String? ?? '';
    final subtitle = now.isEmpty
        ? '${(details['all'] as List).length} 个成员'
        : now;
    final type = details['type'] as String? ?? '';
    final inset = prism.SurfaceLevel.block.colorOf(scheme);
    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            expanded: expanded,
            label: '$name，$subtitle，$type',
            onTap: toggle,
            child: ExcludeSemantics(
              child: prism.Card(
                radius: prism.AppCorner.xl,
                isSelected: expanded,
                onPressed: toggle,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: inset,
                        shape: prism.AppShape.all(14),
                      ),
                      child: Text(
                        name.characters.take(1).toString().toUpperCase(),
                        style: prism.AppTextStyle.callout
                            .of(context, emphasized: true)
                            .copyWith(color: scheme.onSurface),
                      ),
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
                    if (!expanded) ...[
                      const SizedBox(width: 8),
                      Text(
                        type,
                        style: prism.AppTextStyle.caption1
                            .of(context, emphasized: true)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                    const SizedBox(width: 6),
                    Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: expanded ? scheme.primaryContainer : inset,
                        shape: BoxShape.circle,
                      ),
                      child: AnimatedRotation(
                        turns: expanded ? 0.5 : 0,
                        duration: const Duration(milliseconds: 160),
                        child: prism.GlyphIcon(
                          prism.Glyphs.caretDown,
                          size: 15,
                          fill: 1,
                          color: expanded
                              ? scheme.onPrimaryContainer
                              : scheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        ?actions,
      ],
    );
  }
}
