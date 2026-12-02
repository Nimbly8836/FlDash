import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' as prism;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../api/mihomo.dart';
import '../state.dart';
import '../ui/delay_color.dart';
import '../ui/icons/app_glyphs.dart';
import 'common.dart';
import 'filtering.dart';
import 'proxy_groups.dart';

class ProxiesPage extends ConsumerStatefulWidget {
  const ProxiesPage({super.key, required this.header});
  final Widget Function(Widget title, List<Widget> actions) header;
  @override
  ConsumerState<ProxiesPage> createState() => _ProxiesPageState();
}

class _ProxiesPageState extends ConsumerState<ProxiesPage>
    with SingleTickerProviderStateMixin {
  static const _sections = ['策略组', '节点', '代理提供者'];
  late final TabController _tabs;
  int _section = 0;
  bool _searching = false;
  String _kind = '全部';
  List<String> _terms = [];

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: _sections.length, vsync: this)
      ..addListener(_syncSection);
  }

  void _syncSection() {
    if (_section != _tabs.index) setState(() => _section = _tabs.index);
  }

  @override
  void dispose() {
    _tabs.removeListener(_syncSection);
    _tabs.dispose();
    super.dispose();
  }

  late NodeOrder _order =
      NodeOrder.values
          .where((v) => v.name == readSetting('nodeOrder'))
          .firstOrNull ??
      NodeOrder.natural;
  late bool _hide = readSetting('hideFailed') == 'true';
  final _delays = <NodeKey, int>{};
  final _testing = <NodeKey>{};
  final _busyGroups = <String>{};
  final _selecting = <String>{};

  Future<void> _test(ProxyNode n) async {
    final key = nodeKey(n);
    if (!_testing.add(key)) return;
    setState(() {});
    final api = ref.read(mihomoProvider);
    await runAction(context, () async {
      try {
        final data = await api.proxyDelay(
          n.name,
          ref.read(testUrlProvider),
          provider: n.provider,
          timeoutMs: ref.read(testTimeoutProvider),
        );
        if (mounted) _delays[key] = data['delay'] as int? ?? -1;
      } on MihomoException catch (e) {
        if (e.status != 503 && e.status != 504) rethrow;
        if (mounted) _delays[key] = -1;
      }
    });
    if (mounted) setState(() => _testing.remove(key));
  }

  Future<void> _testGroup(String name, List<ProxyNode> members) async {
    if (!_busyGroups.add(name)) return;
    setState(() {});
    final api = ref.read(mihomoProvider);
    await runAction(context, () async {
      final data = await api.groupDelay(
        name,
        ref.read(testUrlProvider),
        timeoutMs: ref.read(testTimeoutProvider),
      );
      if (!mounted) return;
      for (final n in members) {
        final d = data[n.name] as int?;
        _delays[nodeKey(n)] = d != null && d > 0 ? d : -1;
      }
    });
    if (mounted) setState(() => _busyGroups.remove(name));
  }

  Future<void> _select(String group, String? name) async {
    if (!_selecting.add(group)) return;
    setState(() {});
    final api = ref.read(mihomoProvider);
    await runAction(context, () async {
      await api.request(
        ['proxies', group],
        method: name == null ? 'DELETE' : 'PUT',
        body: name == null ? null : {'name': name},
      );
      if (mounted) ref.invalidate(proxiesProvider);
    });
    if (mounted) setState(() => _selecting.remove(group));
  }

  Widget _grid(
    List<ProxyNode> nodes, {
    String? group,
    Json? details,
    List<Widget> actions = const [],
  }) {
    if (nodes.isEmpty && actions.isEmpty) {
      return const SliverToBoxAdapter(child: PageMessage('没有匹配的节点'));
    }
    final selectable = const [
      'Selector',
      'URLTest',
      'Fallback',
    ].contains(details?['type']);
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
      sliver: SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 240,
          mainAxisExtent:
              94 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 2),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        ),
        itemCount: nodes.length + actions.length,
        itemBuilder: (_, i) {
          if (i < actions.length) return actions[i];
          final n = nodes[i - actions.length];
          return _ProxyCard(
            proxy: n,
            selected: details?['now'] == n.name,
            pinned: details?['fixed'] == n.name,
            delay: nodeDelay(n, _delays),
            testing: _testing.contains(nodeKey(n)),
            onTest: n.details.isEmpty || _testing.contains(nodeKey(n))
                ? null
                : () => _test(n),
            onTap: group != null && selectable && !_selecting.contains(group)
                ? () => _select(group, n.name)
                : null,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final source = ref.watch(proxiesProvider);
    final providers = ref.watch(providersProvider('proxies'));
    final entries = source.value?['proxies'] as Json? ?? {};
    final nodes = <ProxyNode>[
      for (final e in entries.entries)
        (name: e.key, details: e.value as Json, provider: null),
    ];
    final byName = {for (final n in nodes) n.name: n};
    for (final e in (providers.value?['providers'] as Json? ?? {}).entries) {
      final data = e.value as Json;
      if ('${data['vehicleType']}'.toLowerCase() == 'compatible') continue;
      for (final p in objects(data['proxies'])) {
        final name = p['name'] as String?;
        if (name == null || entries.containsKey(name)) continue;
        final node = (name: name, details: p, provider: e.key);
        nodes.add(node);
        byName.putIfAbsent(name, () => node);
      }
    }
    List<ProxyNode> members(String group) => [
      for (final name in (entries[group]['all'] as List).whereType<String>())
        byName[name] ??
            (name: name, details: <String, dynamic>{}, provider: null),
    ];
    List<ProxyNode> apply(Iterable<ProxyNode> items, List<String> terms) =>
        visibleNodes(items, terms, _order, _hide, _delays);
    final groups = orderedProxyGroups(entries);
    final kinds = {
      for (final g in groups)
        g: (entries[g]['all'] as List).any((n) => entries[n]?['all'] is List)
            ? '策略组'
            : '节点组',
    };
    final kind = kinds.values.toSet().length > 1 ? _kind : '全部';
    final matched = groups
        .where(
          (g) =>
              proxyMatch(g, _terms) ||
              (entries[g]['all'] as List).whereType<String>().any(
                (n) => proxyMatch(n, _terms),
              ),
        )
        .toList();
    return Column(
      children: [
        widget.header(
          Align(
            alignment: Alignment.centerLeft,
            child: prism.PopupAnchor(
              targetBuilder: (open) => prism.TextButton(
                onPressed: open,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    Flexible(
                      child: Text(
                        _sections[_section],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: prism.AppTextStyle.title2.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                    ),
                    const prism.GlyphIcon(AppGlyphs.chevronDown, size: 14),
                  ],
                ),
              ),
              popupBuilder: (_) => prism.PopupMenu(
                items: [
                  for (final (i, section) in _sections.indexed)
                    prism.PopupMenuItem(
                      label: section,
                      checked: _section == i,
                      glyph: [
                        AppGlyphs.nodeGroup,
                        AppGlyphs.proxies,
                        AppGlyphs.resources,
                      ][i],
                      onPressed: () => _tabs.animateTo(i),
                    ),
                ],
              ),
            ),
          ),
          [
            prism.IconButton(
              tooltip: _searching ? '结束搜索' : '搜索代理',
              icon: prism.GlyphIcon(
                _searching ? AppGlyphs.close : AppGlyphs.search,
              ),
              onPressed: () => setState(() {
                _searching = !_searching;
                if (!_searching) _terms = [];
              }),
            ),
            prism.PopupAnchor(
              targetBuilder: (open) => prism.IconButton(
                tooltip: '代理显示设置',
                onPressed: open,
                icon: prism.GlyphIcon(
                  AppGlyphs.more,
                  color:
                      _hide ||
                          _order != NodeOrder.natural ||
                          (_section == 0 && kind != '全部')
                      ? prism.Theme.of(context).colorScheme.primary
                      : null,
                ),
              ),
              popupBuilder: (_) => prism.PopupMenu(
                items: [
                  if (_section == 0 && kinds.values.toSet().length > 1)
                    prism.PopupMenuItem(
                      glyph: AppGlyphs.filter,
                      label: '分组筛选',
                      detail: kind,
                      subItems: [
                        for (final k in ['全部', '策略组', '节点组'])
                          prism.PopupMenuItem(
                            label: k,
                            detail:
                                '${k == '全部' ? matched.length : matched.where((g) => kinds[g] == k).length}',
                            checked: kind == k,
                            onPressed: () => setState(() => _kind = k),
                          ),
                      ],
                    ),
                  prism.PopupMenuItem(
                    glyph: AppGlyphs.sort,
                    label: '节点排序',
                    detail: _order.label,
                    subItems: [
                      for (final s in NodeOrder.values)
                        prism.PopupMenuItem(
                          label: s.label,
                          checked: _order == s,
                          onPressed: () => setState(() {
                            _order = s;
                            writeSetting('nodeOrder', s.name);
                          }),
                        ),
                    ],
                  ),
                  prism.PopupMenuItem(
                    glyph: AppGlyphs.eyeOff,
                    label: '隐藏不可用节点',
                    checked: _hide,
                    onPressed: () => setState(() {
                      _hide = !_hide;
                      writeSetting('hideFailed', '$_hide');
                    }),
                  ),
                  prism.PopupMenuItem(
                    glyph: AppGlyphs.refresh,
                    label: '刷新代理',
                    section: const prism.PopupMenuSection(),
                    onPressed: () {
                      ref.invalidate(proxiesProvider);
                      ref.invalidate(providersProvider('proxies'));
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_searching)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: prism.SearchField(
              autofocus: true,
              hintText: '搜索组、节点或提供者（空格分词）',
              fill: prism.SurfaceLevel.block.colorOf(
                prism.Theme.of(context).colorScheme,
              ),
              onChanged: (q) => setState(() => _terms = proxyTerms(q)),
            ),
          ),
        if (providers.hasError) const Text('无法读取代理提供者'),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              DataView(
                source,
                retry: () => ref.invalidate(proxiesProvider),
                builder: (_) => ProxyGroups(
                  entries: entries,
                  groups: matched
                      .where((g) => kind == '全部' || kinds[g] == kind)
                      .toList(),
                  terms: _terms,
                  memberSliver: (g) => _grid(
                    apply(
                      members(g),
                      proxyMatch(g, _terms) ? const [] : _terms,
                    ),
                    group: g,
                    details: entries[g] as Json,
                    actions: [
                      if (entries[g]['type'] != 'Relay')
                        _GroupAction(
                          label: _busyGroups.contains(g) ? '测速中…' : '整组测速',
                          onPressed: _busyGroups.contains(g)
                              ? null
                              : () => _testGroup(g, members(g)),
                          glyph: AppGlyphs.speed,
                        ),
                      if ('${entries[g]['fixed'] ?? ''}'.isNotEmpty)
                        _GroupAction(
                          label: '恢复自动选择',
                          onPressed: _selecting.contains(g)
                              ? null
                              : () => _select(g, null),
                          glyph: prism.Glyphs.pin,
                        ),
                    ],
                  ),
                ),
              ),
              DataView(
                source,
                retry: () => ref.invalidate(proxiesProvider),
                builder: (_) => CustomScrollView(
                  slivers: [
                    _grid(
                      apply(
                        nodes.where((n) => n.details['all'] is! List),
                        _terms,
                      ),
                    ),
                  ],
                ),
              ),
              ProviderList(
                kind: 'proxies',
                terms: _terms,
                filterNodes: (name, items) =>
                    apply(items, proxyMatch(name, _terms) ? const [] : _terms),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _GroupAction extends StatelessWidget {
  const _GroupAction({
    required this.label,
    required this.glyph,
    required this.onPressed,
  });
  final String label;
  final prism.Glyph glyph;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = prism.Theme.of(context).colorScheme;
    return prism.Card(
      radius: prism.AppCorner.lg,
      onPressed: onPressed,
      fill: prism.SurfaceLevel.block.colorOf(colors),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 4,
        children: [
          prism.GlyphIcon(glyph, size: 20, color: colors.primary),
          Text(
            label,
            style: prism.AppTextStyle.footnote.of(context, emphasized: true),
          ),
        ],
      ),
    );
  }
}

class _ProxyCard extends StatelessWidget {
  const _ProxyCard({
    required this.proxy,
    required this.selected,
    required this.pinned,
    required this.delay,
    required this.testing,
    this.onTest,
    this.onTap,
  });
  final ProxyNode proxy;
  final bool selected, pinned, testing;
  final int? delay;
  final VoidCallback? onTap, onTest;
  @override
  Widget build(BuildContext context) {
    final colors = prism.Theme.of(context).colorScheme;
    return prism.Card(
      radius: prism.AppCorner.lg,
      enterActionsOnRight: true,
      onPressed: onTap ?? onTest,
      inert: onTap == null && onTest == null,
      isSelected: selected,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Expanded(
                child: Tooltip(
                  message: proxy.name,
                  child: Text(
                    proxy.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: prism.AppTextStyle.subheadline.of(context),
                  ),
                ),
              ),
              if (pinned)
                prism.SelectionBadge(glyph: prism.Glyphs.pin, tonal: !selected)
              else if (selected)
                const prism.SelectionBadge(),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${proxy.details['type'] ?? '—'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: prism.AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: colors.onSurfaceVariant),
                ),
              ),
              if (testing)
                const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                prism.TextButton(
                  onPressed: onTest,
                  style: prism.ButtonStyle(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    foregroundColor: WidgetStatePropertyAll(
                      colors.delayColor(delay),
                    ),
                  ),
                  child: Text(
                    delay == null
                        ? '测速'
                        : delay! < 0
                        ? '失败'
                        : '$delay ms',
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
