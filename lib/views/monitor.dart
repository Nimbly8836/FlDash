import 'dart:async';
import 'dart:collection';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/mihomo.dart';
import '../state.dart';
import 'common.dart';
import 'dashboard/style.dart';

class ConnectionsPage extends ConsumerStatefulWidget {
  const ConnectionsPage({super.key});
  @override
  ConsumerState<ConnectionsPage> createState() => _ConnectionsPageState();
}

class _ConnectionsPageState extends ConsumerState<ConnectionsPage> {
  String _query = '';
  String? _network;
  String _sort = '默认';
  final _closing = <String?>{};

  Future<void> _close(String? id) async {
    final api = ref.read(mihomoProvider);
    if (id == null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('关闭全部连接？'),
          content: const Text('这会断开通过当前 Mihomo 内核的所有活跃连接。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('关闭全部'),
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
    await runAction(
      context,
      () async => api.request(['connections', ?id], method: 'DELETE'),
    );
    if (mounted) setState(() => _closing.remove(id));
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(connectionProvider).value;
    final rows = data?.rows ?? [];
    final filtered = rows.where((row) {
      final meta = row['metadata'] as Json? ?? {};
      return (_network == null || meta['network'] == _network) &&
          matches(_query, [
            meta['host'],
            meta['destinationIP'],
            meta['sourceIP'],
            meta['process'],
            row['rule'],
            row['rulePayload'],
            row['chains'],
          ]);
    }).toList();
    if (_sort != '默认') {
      num value(Json r) => switch (_sort) {
        '下载速度' => data?.speeds[r['id']]?.down ?? 0,
        '上传速度' => data?.speeds[r['id']]?.up ?? 0,
        '下载流量' => number(r['download']),
        _ => number(r['upload']),
      };
      filtered.sort((a, b) => value(b).compareTo(value(a)));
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
              DropdownButton<String>(
                value: _network,
                hint: const Text('全部协议'),
                items: const [
                  DropdownMenuItem(value: null, child: Text('全部协议')),
                  DropdownMenuItem(value: 'tcp', child: Text('TCP')),
                  DropdownMenuItem(value: 'udp', child: Text('UDP')),
                ],
                onChanged: (v) => setState(() => _network = v),
              ),
              const Spacer(),
              PopupMenuButton<String>(
                tooltip: '排序：$_sort',
                initialValue: _sort,
                icon: const Icon(Icons.sort),
                onSelected: (v) => setState(() => _sort = v),
                itemBuilder: (_) => [
                  for (final s in ['默认', '下载速度', '上传速度', '下载流量', '上传流量'])
                    CheckedPopupMenuItem(
                      value: s,
                      checked: s == _sort,
                      child: Text(s),
                    ),
                ],
              ),
              TextButton.icon(
                label: const Text('关闭全部'),
                icon: const Icon(Icons.do_not_disturb_on_outlined),
                onPressed: rows.isEmpty || _closing.contains(null)
                    ? null
                    : () => _close(null),
              ),
            ],
          ),
        ),
        Expanded(
          child: data?.live != true
              ? const PageMessage('正在等待连接数据…')
              : filtered.isEmpty
              ? const PageMessage('没有匹配的活跃连接')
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
                    final speed = data!.speeds[id];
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
                      trailing: IconButton(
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

class RulesPage extends StatelessWidget {
  const RulesPage({super.key});
  @override
  Widget build(BuildContext context) => const DefaultTabController(
    length: 2,
    child: Column(
      children: [
        TabBar(
          tabs: [
            Tab(text: '规则'),
            Tab(text: 'Rule Provider'),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              _Rules(),
              ProviderList(kind: 'rules'),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Rules extends ConsumerStatefulWidget {
  const _Rules();
  @override
  ConsumerState<_Rules> createState() => _RulesState();
}

class _RulesState extends ConsumerState<_Rules> {
  String _query = '';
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
                matches(_query, [e.$2['type'], e.$2['payload'], e.$2['proxy']]),
          )
          .toList();
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SearchBox(
              (q) => setState(() => _query = q),
              hint: '搜索规则或策略',
            ),
          ),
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
  String? _level;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  void _listen() {
    final api = ref.read(onlineClientProvider);
    _subscription = api
        ?.foregroundUpdates('logs', query: {'level': 'debug'})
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
    final filtered = _entries
        .where(
          (e) =>
              (_level == null || e['type'] == _level) &&
              matches(_query, [e['payload']]),
        )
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
                  hint: const Text('全部等级'),
                  value: _level,
                  items: [
                    const DropdownMenuItem(value: null, child: Text('全部等级')),
                    for (final level in ['debug', 'info', 'warning', 'error'])
                      DropdownMenuItem(value: level, child: Text(level)),
                  ],
                  onChanged: (v) => setState(() => _level = v),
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
