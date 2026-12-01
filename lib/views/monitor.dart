import 'dart:async';
import 'dart:collection';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/mihomo.dart';
import '../state.dart';
import 'common.dart';
import 'filtering.dart';
import 'connection_filters.dart';
import 'dashboard/style.dart';

class ConnectionsPage extends ConsumerStatefulWidget {
  const ConnectionsPage({super.key});
  @override
  ConsumerState<ConnectionsPage> createState() => _ConnectionsPageState();
}

class _ConnectionsPageState extends ConsumerState<ConnectionsPage> {
  String _query = '';
  ConnSelection _selection = (
    columns: {},
    hide: false,
    pattern: 'DIRECT|dns-out',
  );
  bool _closedTab = false, _ascending = false;
  final _history = ListQueue<Json>();
  String _sort = '默认';
  final _closing = <String?>{};

  Future<void> _close(String? id, {List<String>? ids}) async {
    final api = ref.read(mihomoProvider);
    if (id == null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(ids == null ? '关闭全部连接？' : '关闭 ${ids.length} 条匹配连接？'),
          content: Text(
            ids == null
                ? '这会断开通过当前 Mihomo 内核的所有活跃连接。'
                : '只关闭当前筛选结果中的连接，其他连接不受影响。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(ids == null ? '关闭全部' : '关闭匹配'),
            ),
          ],
        ),
      );
      if (confirmed != true ||
          !mounted ||
          !identical(api, ref.read(mihomoProvider))) {
        return;
      }
    }
    setState(() => _closing.add(id));
    await runAction(context, () async {
      if (ids == null) {
        await api.request(['connections', ?id], method: 'DELETE');
      } else {
        for (final item in ids) {
          if (!mounted || !identical(api, ref.read(mihomoProvider))) return;
          await api.request(['connections', item], method: 'DELETE');
        }
      }
    });
    if (mounted) setState(() => _closing.remove(id));
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(connectionProvider).value;
    ref.listen(connectionProvider, (before, after) {
      if (before?.value?.live != true || after.value?.live != true) return;
      final current = after.value!.rows.map((r) => r['id']).toSet();
      for (final row in before!.value!.rows) {
        if (!current.contains(row['id'])) {
          _history.addFirst(row);
          if (_history.length > 200) _history.removeLast();
        }
      }
    });
    final rows = _closedTab ? _history.toList() : data?.rows ?? [];
    final hide = _selection.hide && _selection.pattern.isNotEmpty
        ? RegExp(_selection.pattern, caseSensitive: false)
        : null;
    final isFiltering =
        _query.isNotEmpty ||
        hide != null ||
        _selection.columns.values.any((s) => s.isNotEmpty);
    final filtered = rows
        .where(
          (row) => connectionMatches(row, _query, hide, _selection.columns),
        )
        .toList();
    if (_sort != '默认') {
      num value(Json r) => switch (_sort) {
        '下载速度' => data?.speeds[r['id']]?.down ?? 0,
        '上传速度' => data?.speeds[r['id']]?.up ?? 0,
        '下载流量' => number(r['download']),
        _ => number(r['upload']),
      };
      filtered.sort(
        (a, b) => (_ascending ? 1 : -1) * value(a).compareTo(value(b)),
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: SearchBox(
            (q) => setState(() => _query = q),
            hint: '搜索域名、IP、规则或链路',
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(
                child: DropdownButton<bool>(
                  isExpanded: true,
                  value: _closedTab,
                  items: const [
                    DropdownMenuItem(value: false, child: Text('活跃')),
                    DropdownMenuItem(value: true, child: Text('已关闭')),
                  ],
                  onChanged: (v) => setState(() => _closedTab = v!),
                ),
              ),
              IconButton(
                tooltip: '连接筛选',
                icon: Icon(
                  isFiltering ? Icons.filter_alt : Icons.filter_alt_outlined,
                ),
                onPressed: () async {
                  final v = await showDialog<ConnSelection>(
                    context: context,
                    builder: (_) => ConnectionFilterDialog(
                      rows: rows,
                      query: _query,
                      initial: _selection,
                    ),
                  );
                  if (mounted && v != null) setState(() => _selection = v);
                },
              ),
              PopupMenuButton<String>(
                tooltip: '排序：$_sort',
                initialValue: _sort,
                icon: const Icon(Icons.sort),
                onSelected: (v) => setState(() {
                  _ascending = v == _sort && !_ascending;
                  _sort = v;
                }),
                itemBuilder: (_) => [
                  for (final s in ['默认', '下载速度', '上传速度', '下载流量', '上传流量'])
                    CheckedPopupMenuItem(
                      value: s,
                      checked: s == _sort,
                      child: Text(
                        s == _sort && s != '默认'
                            ? '$s ${_ascending ? '↑' : '↓'}'
                            : s,
                      ),
                    ),
                ],
              ),
              if (!_closedTab)
                TextButton.icon(
                  label: Text(isFiltering ? '关闭匹配' : '关闭全部'),
                  icon: const Icon(Icons.do_not_disturb_on_outlined),
                  onPressed: filtered.isEmpty || _closing.contains(null)
                      ? null
                      : () => _close(
                          null,
                          ids: isFiltering
                              ? filtered.map((r) => r['id'] as String).toList()
                              : null,
                        ),
                ),
            ],
          ),
        ),
        Expanded(
          child: !_closedTab && data?.live != true
              ? const PageMessage('正在等待连接数据…')
              : filtered.isEmpty
              ? PageMessage(_closedTab ? '没有匹配的已关闭连接' : '没有匹配的活跃连接')
              : ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, indent: 16, endIndent: 16),
                  itemBuilder: (context, index) {
                    final row = filtered[index];
                    final meta = row['metadata'] as Json? ?? {};
                    final id = row['id'] as String;
                    final host = meta['host'] as String? ?? '';
                    final ip = meta['destinationIP'] as String? ?? '';
                    final port = meta['destinationPort'];
                    final title =
                        '${host.isNotEmpty
                            ? host
                            : ip.isNotEmpty
                            ? ip
                            : '未知目标'}${port == null || port == '' ? '' : ':$port'}';
                    final chains = (row['chains'] as List? ?? []).reversed.join(
                      ' → ',
                    );
                    final rule = [
                      row['rule'],
                      row['rulePayload'],
                    ].where((e) => e != null && e != '').join(' · ');
                    final speed = _closedTab ? null : data?.speeds[id];
                    final total =
                        '↑ ${dashboardTraffic(number(row['upload']))} · ↓ ${dashboardTraffic(number(row['download']))}';
                    final rate = speed == null
                        ? '↑ — · ↓ —'
                        : '↑ ${dashboardTraffic(speed.up)}/s · ↓ ${dashboardTraffic(speed.down)}/s';
                    return ListTile(
                      title: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            [
                              if (ip.isNotEmpty && host.isNotEmpty) ip,
                              '${meta['network'] ?? ''}'.toUpperCase(),
                              rule,
                              chains,
                            ].where((s) => s.isNotEmpty).join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '$rate  /  $total',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                      trailing: _closedTab
                          ? null
                          : IconButton(
                              tooltip: '关闭连接 $title',
                              onPressed: _closing.contains(id)
                                  ? null
                                  : () => _close(id),
                              icon: const Icon(Icons.close),
                            ),
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: Text(title),
                          content: SingleChildScrollView(
                            child: SelectableText(
                              [
                                '目标域名：${host.isEmpty ? '—' : host}',
                                '目标 IP：${ip.isEmpty ? '—' : ip}',
                                '命中规则：$rule',
                                '代理链路：$chains',
                                '当前速度：$rate',
                                '累计流量：$total',
                              ].join('\n'),
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('关闭详情'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class RulesPage extends StatefulWidget {
  const RulesPage({super.key});
  @override
  State<RulesPage> createState() => _RulesPageState();
}

class _RulesPageState extends State<RulesPage> {
  String query = '';
  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: SearchBox(
            (q) => setState(() => query = q),
            hint: '搜索规则内容或提供者名称',
          ),
        ),
        const TabBar(
          tabs: [
            Tab(text: '规则'),
            Tab(text: 'Rule Provider'),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              _Rules(query),
              ProviderList(kind: 'rules', ruleQuery: query),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Rules extends ConsumerStatefulWidget {
  const _Rules(this.query);
  final String query;
  @override
  ConsumerState<_Rules> createState() => _RulesState();
}

class _RulesState extends ConsumerState<_Rules> {
  String? _type;

  @override
  Widget build(BuildContext context) => DataView(
    ref.watch(rulesProvider),
    retry: () => ref.invalidate(rulesProvider),
    builder: (data) {
      final rules = objects(data['rules']);
      final types =
          rules.map((row) => row['type'] as String?).nonNulls.toSet().toList()
            ..sort();
      final type = types.contains(_type) ? _type : null;
      final filtered = rules.indexed
          .where(
            (e) =>
                (type == null || type == e.$2['type']) &&
                matches(widget.query, [e.$2['payload']]),
          )
          .toList();
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    hint: const Text('全部类型'),
                    value: type,
                    items: [
                      const DropdownMenuItem(value: null, child: Text('全部类型')),
                      for (final t in types)
                        DropdownMenuItem(value: t, child: Text(t)),
                    ],
                    onChanged: (v) => setState(() => _type = v),
                  ),
                ),
                const SizedBox(width: 12),
                Text('${filtered.length} / ${rules.length}'),
                IconButton(
                  tooltip: '刷新规则',
                  onPressed: () => ref.invalidate(rulesProvider),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? const PageMessage('没有匹配的规则')
                : ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final (order, rule) = filtered[index];
                      return ListTile(
                        dense: true,
                        leading: Text('${order + 1}'),
                        title: Text(
                          '${rule['payload'] ?? ''}'.isEmpty
                              ? '${rule['type']}'
                              : '${rule['payload']}',
                        ),
                        subtitle: Text('${rule['type']} → ${rule['proxy']}'),
                      );
                    },
                  ),
          ),
        ],
      );
    },
  );
}

class LogsPage extends ConsumerStatefulWidget {
  const LogsPage({super.key});
  @override
  ConsumerState<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends ConsumerState<LogsPage> {
  final _entries = ListQueue<Json>();
  StreamSubscription<Json?>? _subscription;
  bool _paused = false;
  bool _reconnecting = false;
  String _query = '';
  String _level = 'info';
  bool _updatingLevel = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      configProvider.select((v) => v.value?['log-level'] as String?),
      (_, next) {
        if (next == null) return;
        _level = next;
        unawaited(_subscription?.cancel());
        _subscription = null;
        if (!_paused) _listen();
      },
      fireImmediately: true,
    );
  }

  void _listen() {
    if (_level == 'silent') return;
    final api = ref.read(onlineClientProvider);
    _subscription = api
        ?.foregroundUpdates('logs', query: {'level': _level})
        .listen((data) {
          if (!mounted) return;
          if (data == null) {
            setState(() => _reconnecting = true);
          } else if (!_paused) {
            setState(() {
              _reconnecting = false;
              if (_entries.length == 500) _entries.removeFirst();
              final message = '${data['payload'] ?? ''}';
              _entries.add({
                'type': data['type'],
                'payload': message.length > 4096
                    ? '${message.substring(0, 4096)}…'
                    : message,
              });
            });
          }
        });
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final level = ref.watch(configProvider).value?['log-level'] as String?;
    final filtered = _entries
        .where((e) => matches(_query, [e['payload']]))
        .toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: SearchBox((q) => setState(() => _query = q), hint: '搜索日志内容'),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(
                child: DropdownButton<String>(
                  isExpanded: true,
                  hint: const Text('内核日志等级'),
                  value: level,
                  items: [
                    for (final value in {
                      'debug',
                      'info',
                      'warning',
                      'error',
                      'silent',
                      ?level,
                    })
                      DropdownMenuItem(
                        value: value,
                        child: Text('内核日志等级：$value'),
                      ),
                  ],
                  onChanged: level == null || _updatingLevel
                      ? null
                      : (v) async {
                          setState(() => _updatingLevel = true);
                          await runAction(context, () async {
                            await ref
                                .read(mihomoProvider)
                                .request(
                                  ['configs'],
                                  method: 'PATCH',
                                  body: {'log-level': v},
                                );
                            if (mounted) ref.invalidate(configProvider);
                          });
                          if (mounted) setState(() => _updatingLevel = false);
                        },
                ),
              ),
              IconButton(
                tooltip: _paused ? '恢复日志' : '暂停日志',
                onPressed: () {
                  setState(() => _paused = !_paused);
                  if (_paused) {
                    unawaited(_subscription?.cancel());
                    _subscription = null;
                  } else {
                    _listen();
                  }
                },
                icon: Icon(_paused ? Icons.play_arrow : Icons.pause),
              ),
              IconButton(
                tooltip: '清空显示日志',
                onPressed: () => setState(_entries.clear),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
        ),
        if (_paused || _reconnecting)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(_paused ? '日志已暂停，暂停期间的日志不会保留。' : '日志流正在重连…'),
          ),
        Expanded(
          child: filtered.isEmpty
              ? const PageMessage('暂无匹配的实时日志')
              : ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final log = filtered[filtered.length - 1 - index];
                    return ListTile(
                      dense: true,
                      leading: Text('${log['type'] ?? ''}'.toUpperCase()),
                      title: SelectableText('${log['payload'] ?? ''}'),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
