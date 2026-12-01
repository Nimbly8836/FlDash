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
  const ProxiesPage({super.key});
  @override
  ConsumerState<ProxiesPage> createState() => _ProxiesPageState();
}

class _ProxiesPageState extends ConsumerState<ProxiesPage> {
  List<String> _terms = [];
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
      final data = await api.groupDelay(name, ref.read(testUrlProvider));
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

  Widget _grid(List<ProxyNode> nodes, {String? group, Json? details}) {
    if (nodes.isEmpty) {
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
        itemCount: nodes.length,
        itemBuilder: (_, i) {
          final n = nodes[i];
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
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 8, 0),
            child: Row(
              children: [
                Expanded(
                  child: SearchBox(
                    (q) => setState(() => _terms = proxyTerms(q)),
                    hint: '搜索组、节点或提供者（空格分词）',
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: '代理显示设置',
                  icon: const Icon(Icons.tune),
                  onSelected: (v) => setState(() {
                    if (v == 'hide') {
                      _hide = !_hide;
                      writeSetting('hideFailed', '$_hide');
                    } else {
                      _order = NodeOrder.values.byName(v);
                      writeSetting('nodeOrder', v);
                    }
                  }),
                  itemBuilder: (_) => [
                    for (final s in NodeOrder.values)
                      CheckedPopupMenuItem(
                        value: s.name,
                        checked: s == _order,
                        child: Text(s.label),
                      ),
                    const PopupMenuDivider(),
                    CheckedPopupMenuItem(
                      value: 'hide',
                      checked: _hide,
                      child: const Text('隐藏不可用节点'),
                    ),
                  ],
                ),
                IconButton(
                  tooltip: '刷新代理',
                  icon: const prism.GlyphIcon(AppGlyphs.refresh),
                  onPressed: () {
                    ref.invalidate(proxiesProvider);
                    ref.invalidate(providersProvider('proxies'));
                  },
                ),
              ],
            ),
          ),
          const TabBar(
            tabs: [
              Tab(text: '策略组'),
              Tab(text: '节点'),
              Tab(text: '代理提供者'),
            ],
          ),
          if (providers.hasError) const Text('无法读取代理提供者'),
          Expanded(
            child: TabBarView(
              children: [
                DataView(
                  source,
                  retry: () => ref.invalidate(proxiesProvider),
                  builder: (_) => ProxyGroups(
                    entries: entries,
                    terms: _terms,
                    memberSliver: (g) => _grid(
                      apply(
                        members(g),
                        proxyMatch(g, _terms) ? const [] : _terms,
                      ),
                      group: g,
                      details: entries[g] as Json,
                    ),
                    actions: (g) => Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (entries[g]['type'] != 'Relay')
                          IconButton(
                            tooltip: '测试策略组延迟',
                            onPressed: _busyGroups.contains(g)
                                ? null
                                : () => _testGroup(g, members(g)),
                            icon: const prism.GlyphIcon(AppGlyphs.speed),
                          ),
                        if ('${entries[g]['fixed'] ?? ''}'.isNotEmpty)
                          IconButton(
                            tooltip: '恢复自动选择',
                            onPressed: _selecting.contains(g)
                                ? null
                                : () => _select(g, null),
                            icon: const Icon(Icons.push_pin_outlined),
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
                  filterNodes: (name, items) => apply(
                    items,
                    proxyMatch(name, _terms) ? const [] : _terms,
                  ),
                ),
              ],
            ),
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
