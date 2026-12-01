import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:prism_ui/icons/icons.dart' as prism;

import '../api/mihomo.dart';
import '../state.dart';
import '../ui/icons/app_glyphs.dart';
import 'common.dart';

/// Only core proxies with members are groups. GLOBAL.all normally preserves
/// profile order, unlike the keys of the /proxies JSON object.
List<String> orderedProxyGroups(Json entries) {
  final groups = entries.entries
      .where((e) => e.value is Json && e.value['all'] is List)
      .map((e) => e.key)
      .toSet();
  final order = (entries['GLOBAL'] as Json?)?['all'] as List? ?? [];
  return <String>{
    ...order.whereType<String>().where(
      (name) => name != 'GLOBAL' && groups.contains(name),
    ),
    ...groups.where((name) => name != 'GLOBAL'),
    if (groups.contains('GLOBAL')) 'GLOBAL',
  }.toList();
}

class ProxyGroups extends ConsumerStatefulWidget {
  const ProxyGroups({super.key, required this.memberSliver});
  final Widget Function(String group) memberSliver;
  @override
  ConsumerState<ProxyGroups> createState() => _ProxyGroupsState();
}

class _ProxyGroupsState extends ConsumerState<ProxyGroups> {
  String? _expanded;
  bool _searching = false;
  String _query = '';

  @override
  Widget build(BuildContext context) => DataView(
    ref.watch(proxiesProvider),
    retry: () => ref.invalidate(proxiesProvider),
    builder: (data) {
      final entries = data['proxies'] as Json? ?? {};
      final all = orderedProxyGroups(entries);
      final groups = all
          .where(
            (name) => matches(_query, [
              name,
              entries[name]['now'],
              entries[name]['type'],
            ]),
          )
          .toList();
      return LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 610 ? 2 : 1;
          final index = groups.indexOf(_expanded ?? '');
          final split = index < 0
              ? groups.length
              : ((index ~/ columns + 1) * columns).clamp(0, groups.length);
          Widget headers(List<String> names) => SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisExtent:
                  64 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 2),
              crossAxisSpacing: 14,
              mainAxisSpacing: 12,
            ),
            itemCount: names.length,
            itemBuilder: (_, i) {
              final name = names[i];
              return _GroupHeader(
                name: name,
                details: entries[name] as Json,
                expanded: _expanded == name,
                toggle: () =>
                    setState(() => _expanded = _expanded == name ? null : name),
              );
            },
          );
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: _searching
                          ? SearchBox(
                              (q) => setState(() => _query = q),
                              hint: '搜索策略组或当前选项',
                            )
                          : Text(
                              '${all.length} 个策略组',
                              style: prism.AppTextStyle.footnote.of(context),
                            ),
                    ),
                    IconButton(
                      tooltip: _searching ? '结束搜索' : '搜索策略组',
                      icon: Icon(_searching ? Icons.close : Icons.search),
                      onPressed: () => setState(() {
                        _searching = !_searching;
                        _query = '';
                      }),
                    ),
                    IconButton(
                      tooltip: '刷新策略组',
                      icon: const prism.GlyphIcon(AppGlyphs.refresh),
                      onPressed: () {
                        ref.invalidate(proxiesProvider);
                        ref.invalidate(providersProvider('proxies'));
                      },
                    ),
                  ],
                ),
              ),
              Expanded(
                child: groups.isEmpty
                    ? PageMessage(
                        all.isEmpty ? '当前内核没有策略组，可在「节点」查看独立节点。' : '没有匹配的策略组',
                      )
                    : CustomScrollView(
                        slivers: [
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
                            sliver: headers(groups.sublist(0, split)),
                          ),
                          if (index >= 0) widget.memberSliver(groups[index]),
                          if (split < groups.length)
                            SliverPadding(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                              sliver: headers(groups.sublist(split)),
                            ),
                        ],
                      ),
              ),
            ],
          );
        },
      );
    },
  );
}

/// Adapted from FlClash views/proxies/list.dart: filled monogram, two-line
/// summary, type label and a compact tonal disclosure button.
class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.name,
    required this.details,
    required this.expanded,
    required this.toggle,
  });
  final String name;
  final Json details;
  final bool expanded;
  final VoidCallback toggle;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final now = details['now'] as String? ?? '';
    final subtitle = now.isEmpty
        ? '${(details['all'] as List).length} 个成员'
        : now;
    final type = details['type'] as String? ?? '';
    final inset = prism.SurfaceLevel.block.colorOf(scheme);
    return Semantics(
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
              const SizedBox(width: 8),
              Text(
                type,
                style: prism.AppTextStyle.caption1
                    .of(context, emphasized: true)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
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
                  turns: expanded ? .5 : 0,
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
    );
  }
}
