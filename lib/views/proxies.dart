import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' as prism;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../api/mihomo.dart';
import '../state.dart';
import '../ui/delay_color.dart';
import '../ui/icons/app_glyphs.dart';
import 'common.dart';
import 'proxy_groups.dart';

class ProxiesPage extends StatelessWidget {
  const ProxiesPage({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Column(
      children: [
        const TabBar(
          tabs: [
            Tab(text: '策略组'),
            Tab(text: '节点'),
            Tab(text: '代理提供者'),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              ProxyGroups(
                memberSliver: (name) =>
                    _Proxies(key: ValueKey(name), groupName: name),
              ),
              const CustomScrollView(slivers: [_Proxies()]),
              const ProviderList(kind: 'proxies'),
            ],
          ),
        ),
      ],
    ),
  );
}

typedef _Proxy = ({String name, Json details, String? provider});

class _Proxies extends ConsumerStatefulWidget {
  const _Proxies({super.key, this.groupName});
  final String? groupName;
  @override
  ConsumerState<_Proxies> createState() => _ProxiesState();
}

class _ProxiesState extends ConsumerState<_Proxies> {
  String? _type;
  String _query = '';
  String _sort = '默认';
  final _delays = <(String?, String), int>{};
  final _testing = <(String?, String)>{};
  bool _testingGroup = false;
  bool _selecting = false;

  int? _delay(_Proxy proxy) {
    final tested = _delays[(proxy.provider, proxy.name)];
    if (tested != null) return tested;
    final history = objects(proxy.details['history']);
    final delay = history.lastOrNull?['delay'] as int?;
    return delay == 0 || proxy.details['alive'] == false ? -1 : delay;
  }

  Future<void> _test(_Proxy proxy) async {
    final key = (proxy.provider, proxy.name);
    setState(() => _testing.add(key));
    final api = ref.read(mihomoProvider);
    final url = ref.read(testUrlProvider);
    await runAction(context, () async {
      try {
        final result = await api.proxyDelay(
          proxy.name,
          url,
          provider: proxy.provider,
        );
        if (mounted) {
          setState(() => _delays[key] = (result['delay'] as int?) ?? -1);
        }
      } on MihomoException catch (error) {
        if (mounted && (error.status == 503 || error.status == 504)) {
          setState(() => _delays[key] = -1);
        } else {
          rethrow;
        }
      }
    });
    if (mounted) setState(() => _testing.remove(key));
  }

  Future<void> _testGroup(String group, List<_Proxy> members) async {
    setState(() => _testingGroup = true);
    final api = ref.read(mihomoProvider);
    final url = ref.read(testUrlProvider);
    await runAction(context, () async {
      final result = await api.groupDelay(group, url);
      if (mounted) {
        setState(() {
          for (final member in members) {
            final delay = result[member.name] as int?;
            _delays[(member.provider, member.name)] = (delay ?? 0) > 0
                ? delay!
                : -1;
          }
        });
      }
    });
    if (mounted) setState(() => _testingGroup = false);
  }

  Future<void> _select(String group, String? node) async {
    setState(() => _selecting = true);
    final api = ref.read(mihomoProvider);
    await runAction(context, () async {
      await api.request(
        ['proxies', group],
        method: node == null ? 'DELETE' : 'PUT',
        body: node == null ? null : {'name': node},
      );
      if (mounted) ref.invalidate(proxiesProvider);
    });
    if (mounted) setState(() => _selecting = false);
  }

  @override
  Widget build(BuildContext context) {
    final source = ref.watch(proxiesProvider);
    final providers = ref.watch(providersProvider('proxies'));
    final data = source.value;
    if (source.hasError || data == null) {
      return SliverToBoxAdapter(
        child: DataView(
          source,
          retry: () => ref.invalidate(proxiesProvider),
          builder: (_) => const SizedBox.shrink(),
        ),
      );
    }

    final proxies = <String, _Proxy>{};
    final entries = data['proxies'] as Json? ?? {};
    for (final entry in entries.entries) {
      proxies[entry.key] = (
        name: entry.key,
        details: entry.value as Json,
        provider: null,
      );
    }
    final providerOnly = <_Proxy>[];
    for (final entry
        in (providers.value?['providers'] as Json? ?? {}).entries) {
      for (final details in objects((entry.value as Json)['proxies'])) {
        final name = details['name'] as String?;
        if (name == null) continue;
        if (proxies[name]?.provider == null && proxies.containsKey(name)) {
          continue;
        }
        final proxy = (name: name, details: details, provider: entry.key);
        proxies.putIfAbsent(name, () => proxy);
        providerOnly.add(proxy);
      }
    }
    final group = proxies[widget.groupName];
    if (widget.groupName != null && group == null) {
      return const SliverToBoxAdapter();
    }
    final memberNames =
        (group?.details['all'] as List?)?.whereType<String>().toList() ?? [];
    final members = [
      for (final name in memberNames)
        proxies[name] ??
            (name: name, details: <String, dynamic>{}, provider: null),
    ];
    final pool = group == null
        ? [
            ...proxies.values.where(
              (p) => p.provider == null && p.details['all'] is! List,
            ),
            ...providerOnly,
          ]
        : members;
    final types =
        pool.map((p) => p.details['type'] as String?).nonNulls.toSet().toList()
          ..sort();
    final type = types.contains(_type) ? _type : null;
    final filtered = pool
        .where(
          (p) =>
              (type == null || p.details['type'] == type) &&
              matches(_query, [p.name, p.details['type'], p.provider]),
        )
        .toList();
    if (_sort == '名称') {
      filtered.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
    }
    if (_sort == '延迟') {
      int sortDelay(_Proxy p) => switch (_delay(p)) {
        final int n when n > 0 => n,
        _ => 100000,
      };
      filtered.sort((a, b) => sortDelay(a).compareTo(sortDelay(b)));
    }
    final groupType = group?.details['type'];
    final canSelect = const [
      'Selector',
      'URLTest',
      'Fallback',
    ].contains(groupType);
    final computed = canSelect && groupType != 'Selector';
    final selected = group?.details['now'];
    final fixed = group?.details['fixed'];
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Text(
                    group == null
                        ? '全部节点 · ${pool.length}'
                        : '${group.name} · ${members.length} 个成员',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: prism.AppTextStyle.subheadline.of(
                      context,
                      emphasized: true,
                    ),
                  ),
                ),
                if (group != null && groupType != 'Relay')
                  IconButton(
                    tooltip: '测试策略组延迟',
                    onPressed: _testingGroup
                        ? null
                        : () => _testGroup(group.name, members),
                    icon: _testingGroup
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const prism.GlyphIcon(AppGlyphs.speed),
                  ),
                if (computed && fixed is String && fixed.isNotEmpty)
                  IconButton(
                    tooltip: '恢复自动选择',
                    onPressed: _selecting
                        ? null
                        : () => _select(group!.name, null),
                    icon: const Icon(Icons.push_pin_outlined),
                  ),
                IconButton(
                  tooltip: '刷新代理',
                  onPressed: () {
                    ref.invalidate(proxiesProvider);
                    ref.invalidate(providersProvider('proxies'));
                  },
                  icon: const prism.GlyphIcon(AppGlyphs.refresh),
                ),
              ],
            ),
          ),
        ),
        if (group == null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: SearchBox(
                (q) => setState(() => _query = q),
                hint: '搜索节点、协议或提供者',
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              spacing: 12,
              children: [
                Expanded(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: type,
                    hint: const Text('全部协议'),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('全部协议')),
                      for (final item in types)
                        DropdownMenuItem(
                          value: item,
                          child: Text(item, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setState(() => _type = v),
                  ),
                ),
                DropdownButton(
                  value: _sort,
                  items: [
                    for (final sort in ['默认', '名称', '延迟'])
                      DropdownMenuItem(value: sort, child: Text('排序：$sort')),
                  ],
                  onChanged: (v) => setState(() => _sort = v!),
                ),
              ],
            ),
          ),
        ),
        if (providers.hasError)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('无法读取代理提供者；仅显示内核返回的节点信息。'),
            ),
          ),
        if (filtered.isEmpty)
          const SliverToBoxAdapter(child: PageMessage('没有匹配的节点'))
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 240,
                mainAxisExtent:
                    94 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 2),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: filtered.length,
              itemBuilder: (_, index) {
                final proxy = filtered[index];
                return _ProxyCard(
                  proxy: proxy,
                  selected: selected == proxy.name,
                  pinned: fixed == proxy.name,
                  delay: _delay(proxy),
                  testing: _testing.contains((proxy.provider, proxy.name)),
                  onTest:
                      proxy.details.isEmpty ||
                          _testing.contains((proxy.provider, proxy.name))
                      ? null
                      : () => _test(proxy),
                  onTap: group != null && canSelect && !_selecting
                      ? () => _select(group.name, proxy.name)
                      : null,
                );
              },
            ),
          ),
      ],
    );
  }
}

/// FlClash compact node card: superellipse press surface, selection badge,
/// protocol footer and color-coded delay action. Selection now calls Mihomo.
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
  final _Proxy proxy;
  final bool selected;
  final bool pinned;
  final int? delay;
  final bool testing;
  final VoidCallback? onTap;
  final VoidCallback? onTest;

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
