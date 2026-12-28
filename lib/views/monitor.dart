import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prism_ui/icons/icons.dart' as prism;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../api/mihomo.dart';
import '../state.dart';
import '../ui/format.dart';
import '../ui/icons/app_glyphs.dart';
import '../ui/theme_widgets.dart';
import 'common.dart';
import 'connection_filters.dart';
import 'dashboard/style.dart';
import 'filtering.dart';

typedef PageHeaderBuilder = Widget Function(Widget title, List<Widget> actions);

const _connSorts = ['默认', '下载速度', '上传速度', '下载流量', '上传流量', '连接时间', '目标域名'];

const _connTableColumns = [
  prism.TableColumn('target', '目标', flex: 2.2),
  prism.TableColumn('rule', '规则', flex: 1.4),
  prism.TableColumn('chain', '代理链', flex: 1.5),
  prism.TableColumn('speed', '速率', width: 155, end: true),
  prism.TableColumn('traffic', '流量', width: 155, end: true),
  prism.TableColumn('age', '时长', width: 78, end: true),
  prism.TableColumn('action', '', width: 44, resizable: false),
];

const _pageTransitionDelay = Duration(milliseconds: 320);
const _connPageSize = 50;
const _rulePageSize = 80;
const _logPageSize = 60;
const _logBatchInterval = Duration(milliseconds: 150);

Widget _lazyFooter(
  BuildContext context, {
  required int shown,
  required int total,
  required VoidCallback onLoadMore,
}) {
  final scheme = prism.Theme.of(context).colorScheme;
  return Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
    child: Center(
      child: prism.TextButton(
        onPressed: onLoadMore,
        child: Text(
          '已加载 $shown / $total 条 · 点击或继续滚动加载更多',
          style: prism.AppTextStyle.caption1
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant),
        ),
      ),
    ),
  );
}

class ConnectionsPage extends ConsumerStatefulWidget {
  const ConnectionsPage({
    super.key,
    required this.header,
    this.searchTrigger = 0,
  });
  final PageHeaderBuilder header;
  final int searchTrigger;

  @override
  ConsumerState<ConnectionsPage> createState() => _ConnectionsPageState();
}

class _ConnectionsPageState extends ConsumerState<ConnectionsPage> {
  String _query = '';
  bool _searching = false;
  bool _paused = false;
  bool _ready = false;
  Timer? _readyTimer;
  int _visibleLimit = _connPageSize;
  Connections? _frozen;
  late bool _tableMode = readSetting('connTableMode') == 'true';
  Map<String, double> _columnOverrides = const {};
  ConnSelection _selection = (
    columns: {},
    hide: false,
    pattern: 'DIRECT|dns-out',
  );
  bool _closedTab = false, _ascending = false;
  final _history = ListQueue<Json>();
  String _sort = '默认';
  final _closing = <String?>{};

  @override
  void initState() {
    super.initState();
    _readyTimer = Timer(_pageTransitionDelay, () {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  void dispose() {
    _readyTimer?.cancel();
    super.dispose();
  }

  void _resetLimit() => _visibleLimit = _connPageSize;

  bool _handleScroll(ScrollNotification notification, int total) {
    if (_visibleLimit < total &&
        notification.metrics.pixels >=
            notification.metrics.maxScrollExtent - 280) {
      setState(() => _visibleLimit += _connPageSize);
    }
    return false;
  }

  @override
  void didUpdateWidget(ConnectionsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searchTrigger != oldWidget.searchTrigger) {
      setState(() => _searching = true);
    }
  }

  Future<void> _close(String? id, {List<String>? ids}) async {
    final api = ref.read(mihomoProvider);
    if (id == null) {
      final confirmed = await showPrismConfirm(
        context,
        title: ids == null ? '关闭全部连接？' : '关闭 ${ids.length} 条匹配连接？',
        message: ids == null
            ? '这会断开通过当前 Mihomo 内核的所有活跃连接。'
            : '只关闭当前筛选结果中的连接，其他连接不受影响。',
        confirmLabel: ids == null ? '关闭全部' : '关闭匹配',
        destructive: true,
      );
      if (!confirmed || !mounted || !identical(api, ref.read(mihomoProvider))) {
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

  String _targetTitle(Json row) {
    final meta = row['metadata'] as Json? ?? {};
    final host = meta['host'] as String? ?? '';
    final ip = meta['destinationIP'] as String? ?? '';
    final port = meta['destinationPort'];
    return '${host.isNotEmpty
        ? host
        : ip.isNotEmpty
        ? ip
        : '未知目标'}${port == null || port == '' ? '' : ':$port'}';
  }

  void _openDetails(Json row, Traffic? speed) {
    final id = row['id'] as String;
    final meta = row['metadata'] as Json? ?? {};
    final title = _targetTitle(row);
    final chains = (row['chains'] as List? ?? []).reversed.join(' → ');
    final rule = [
      row['rule'],
      row['rulePayload'],
    ].where((e) => e != null && e != '').join(' · ');
    final total =
        '↑ ${dashboardTraffic(number(row['upload']))} · ↓ ${dashboardTraffic(number(row['download']))}';
    final rate = speed == null
        ? '↑ — · ↓ —'
        : '↑ ${dashboardTraffic(speed.up)}/s · ↓ ${dashboardTraffic(speed.down)}/s';
    final duration = formatDurationSince(row['start']);
    final startedAt = formatRelativeTime(row['start']);
    final source = [
      meta['sourceIP'],
      meta['sourcePort'],
    ].where((e) => e != null && e != '').join(':');
    final inbound = [
      meta['type'],
      meta['inboundName'],
      if ('${meta['inboundIP'] ?? ''}'.isNotEmpty)
        '${meta['inboundIP']}:${meta['inboundPort'] ?? ''}',
    ].where((e) => e != null && e != '').join(' · ');
    final destIp = [
      meta['destinationIP'],
      meta['destinationPort'],
    ].where((e) => e != null && e != '').join(':');

    Widget detailItem(String label, Object? raw) {
      final value = '${raw ?? ''}'.trim();
      final text = value.isEmpty ? '—' : value;
      return prism.Card(
        fill: Colors.transparent,
        radius: 0,
        inert: value.isEmpty,
        onPressed: value.isEmpty
            ? null
            : () {
                Clipboard.setData(ClipboardData(text: value));
                showFeedback(
                  context,
                  '已复制 $label',
                  level: prism.BannerLevel.success,
                );
              },
        child: prism.ListRow(
          title: Text(label),
          subtitle: Text(text),
          trailing: value.isEmpty
              ? null
              : const prism.GlyphIcon(AppGlyphs.copy, size: 15),
        ),
      );
    }

    prism.showModalSideSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 10),
              child: Row(
                children: [
                  const prism.GlyphIcon(AppGlyphs.connections, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: prism.AppTextStyle.title3.of(
                        sheetContext,
                        emphasized: true,
                      ),
                    ),
                  ),
                  prism.IconButton(
                    tooltip: '关闭详情',
                    icon: const prism.GlyphIcon(AppGlyphs.close),
                    onPressed: () => Navigator.pop(sheetContext),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
                children: [
                  const prism.ListHeader(title: '目标与路由', atTop: true),
                  PrismCardSection(
                    children: [
                      detailItem('目标域名', meta['host']),
                      if ('${meta['sniffHost'] ?? ''}'.isNotEmpty)
                        detailItem('嗅探域名', meta['sniffHost']),
                      detailItem('目标 IP', destIp),
                      if ('${meta['remoteDestination'] ?? ''}'.isNotEmpty)
                        detailItem('远端目标', meta['remoteDestination']),
                      detailItem('命中规则', rule),
                      detailItem('代理链路', chains),
                      if ('${meta['dnsMode'] ?? ''}'.isNotEmpty)
                        detailItem('DNS 模式', meta['dnsMode']),
                    ],
                  ),
                  const prism.ListHeader(title: '来源与进程'),
                  PrismCardSection(
                    children: [
                      detailItem(
                        '协议网络',
                        '${meta['network'] ?? ''}'.toUpperCase(),
                      ),
                      detailItem('入站信息', inbound),
                      detailItem('来源地址', source),
                      if ('${meta['process'] ?? ''}'.isNotEmpty)
                        detailItem('进程名', meta['process']),
                      if ('${meta['processPath'] ?? ''}'.isNotEmpty)
                        detailItem('进程路径', meta['processPath']),
                      if (meta['uid'] != null && '${meta['uid']}' != '0')
                        detailItem('UID', meta['uid']),
                    ],
                  ),
                  const prism.ListHeader(title: '流量与时间'),
                  PrismCardSection(
                    children: [
                      detailItem('当前速度', rate),
                      detailItem('累计流量', total),
                      detailItem(
                        '持续时长',
                        duration.isEmpty
                            ? startedAt
                            : '$duration${startedAt.isEmpty ? '' : '（开始于 $startedAt）'}',
                      ),
                      detailItem('连接 ID', id),
                    ],
                  ),
                ],
              ),
            ),
            if (!_closedTab)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: prism.FilledButton(
                  onPressed: _closing.contains(id)
                      ? null
                      : () {
                          Navigator.pop(sheetContext);
                          _close(id);
                        },
                  child: const Text('断开此连接'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = _ready || MediaQuery.disableAnimationsOf(context);
    final liveData = ready ? ref.watch(connectionProvider).value : null;
    if (ready) {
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
    }
    final data = _paused ? (_frozen ?? liveData) : liveData;
    final rows = _closedTab ? _history.toList() : data?.rows ?? [];
    RegExp? hide;
    if (_selection.hide && _selection.pattern.isNotEmpty) {
      try {
        hide = RegExp(_selection.pattern, caseSensitive: false);
      } on FormatException {
        hide = null;
      }
    }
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
      int compare(Json a, Json b) {
        if (_sort == '目标域名') {
          return _targetTitle(
            a,
          ).toLowerCase().compareTo(_targetTitle(b).toLowerCase());
        }
        if (_sort == '连接时间') {
          final ta = parseMihomoTime(a['start'])?.millisecondsSinceEpoch ?? 0;
          final tb = parseMihomoTime(b['start'])?.millisecondsSinceEpoch ?? 0;
          return ta.compareTo(tb);
        }
        num value(Json r) => switch (_sort) {
          '下载速度' => data?.speeds[r['id']]?.down ?? 0,
          '上传速度' => data?.speeds[r['id']]?.up ?? 0,
          '下载流量' => number(r['download']),
          _ => number(r['upload']),
        };
        return value(a).compareTo(value(b));
      }

      filtered.sort((a, b) => (_ascending ? 1 : -1) * compare(a, b));
    }

    final scheme = prism.Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final useTable = wide && _tableMode;
    final totalUp = filtered.fold<num>(0, (s, r) => s + number(r['upload']));
    final totalDown = filtered.fold<num>(
      0,
      (s, r) => s + number(r['download']),
    );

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
                        _closedTab ? '已关闭连接' : '活跃连接',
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
                  prism.PopupMenuItem(
                    label: '活跃连接',
                    detail: '${data?.rows.length ?? 0}',
                    checked: !_closedTab,
                    glyph: AppGlyphs.connections,
                    onPressed: () => setState(() {
                      _closedTab = false;
                      _resetLimit();
                    }),
                  ),
                  prism.PopupMenuItem(
                    label: '已关闭连接',
                    detail: '${_history.length}',
                    checked: _closedTab,
                    glyph: AppGlyphs.clock,
                    onPressed: () => setState(() {
                      _closedTab = true;
                      _resetLimit();
                    }),
                  ),
                ],
              ),
            ),
          ),
          [
            prism.IconButton(
              tooltip: _searching ? '结束搜索' : '搜索连接',
              icon: prism.GlyphIcon(
                _searching ? AppGlyphs.close : AppGlyphs.search,
              ),
              onPressed: () => setState(() {
                _searching = !_searching;
                if (!_searching) _query = '';
              }),
            ),
            if (!_closedTab)
              prism.IconButton(
                tooltip: _paused ? '恢复连接刷新' : '暂停连接刷新',
                icon: Icon(
                  _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                  size: 20,
                  color: _paused ? scheme.primary : null,
                ),
                onPressed: () => setState(() {
                  _paused = !_paused;
                  _frozen = _paused ? liveData : null;
                }),
              ),
            prism.IconButton(
              tooltip: '连接筛选',
              icon: prism.GlyphIcon(
                AppGlyphs.filter,
                color:
                    hide != null ||
                        _selection.columns.values.any((s) => s.isNotEmpty)
                    ? scheme.primary
                    : null,
              ),
              onPressed: () async {
                final v = await showConnectionFilterSheet(
                  context,
                  rows: rows,
                  query: _query,
                  initial: _selection,
                );
                if (mounted && v != null) {
                  setState(() {
                    _selection = v;
                    _resetLimit();
                  });
                }
              },
            ),
            prism.PopupAnchor(
              targetBuilder: (open) => prism.IconButton(
                tooltip: '排序：$_sort',
                onPressed: open,
                icon: prism.GlyphIcon(
                  AppGlyphs.sort,
                  color: _sort != '默认' ? scheme.primary : null,
                ),
              ),
              popupBuilder: (_) => prism.PopupMenu(
                items: [
                  for (final s in _connSorts)
                    prism.PopupMenuItem(
                      label: s == _sort && s != '默认'
                          ? '$s ${_ascending ? '↑' : '↓'}'
                          : s,
                      checked: s == _sort,
                      onPressed: () => setState(() {
                        _ascending = s == _sort && !_ascending;
                        _sort = s;
                        _resetLimit();
                      }),
                    ),
                ],
              ),
            ),
            if (wide)
              prism.IconButton(
                tooltip: _tableMode ? '切换卡片视图' : '切换表格视图',
                icon: Icon(
                  _tableMode
                      ? Icons.view_agenda_outlined
                      : Icons.table_rows_outlined,
                  size: 20,
                  color: _tableMode ? scheme.primary : null,
                ),
                onPressed: () => setState(() {
                  _tableMode = !_tableMode;
                  writeSetting('connTableMode', '$_tableMode');
                }),
              ),
            if (_closedTab)
              prism.IconButton(
                tooltip: '清空已关闭记录',
                icon: const prism.GlyphIcon(AppGlyphs.clearAll),
                onPressed: _history.isEmpty
                    ? null
                    : () => setState(_history.clear),
              )
            else
              prism.TextButton.icon(
                onPressed: filtered.isEmpty || _closing.contains(null)
                    ? null
                    : () => _close(
                        null,
                        ids: isFiltering
                            ? filtered.map((r) => r['id'] as String).toList()
                            : null,
                      ),
                icon: const prism.GlyphIcon(AppGlyphs.block, size: 16),
                label: Text(isFiltering ? '关闭匹配' : '关闭全部'),
              ),
          ],
        ),
        if (_searching)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: prism.SearchField(
              autofocus: true,
              hintText: '搜索域名、IP、规则或链路',
              fill: prism.SurfaceLevel.block.colorOf(scheme),
              onChanged: (q) => setState(() {
                _query = q.trim().toLowerCase();
                _resetLimit();
              }),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: Row(
            spacing: 8,
            children: [
              prism.TonalChip(
                label: isFiltering
                    ? '${filtered.length} / ${rows.length} 条'
                    : '${rows.length} 条连接',
                color: prism.SurfaceLevel.block.colorOf(scheme),
                foregroundColor: scheme.onSurfaceVariant,
              ),
              prism.TonalChip(
                label:
                    '↑ ${dashboardTraffic(totalUp)} · ↓ ${dashboardTraffic(totalDown)}',
                color: prism.SurfaceLevel.block.colorOf(scheme),
                foregroundColor: scheme.onSurfaceVariant,
              ),
              if (_paused && !_closedTab)
                prism.TonalChip(
                  label: '已暂停 · 点击恢复',
                  color: scheme.warningContainer,
                  foregroundColor: scheme.onWarningContainer,
                  onPressed: () => setState(() {
                    _paused = false;
                    _frozen = null;
                  }),
                ),
            ],
          ),
        ),
        Expanded(
          child: !ready
              ? const Center(child: prism.ActivityIndicator.page())
              : !_closedTab && data?.live != true
              ? const PageMessage('正在等待连接数据…', glyph: AppGlyphs.connections)
              : filtered.isEmpty
              ? PageMessage(
                  _closedTab ? '没有匹配的已关闭连接' : '没有匹配的活跃连接',
                  glyph: AppGlyphs.connections,
                )
              : useTable
              ? _buildTable(context, filtered, data)
              : _buildCards(context, filtered, data),
        ),
      ],
    );
  }

  Widget _buildCards(
    BuildContext context,
    List<Json> filtered,
    Connections? data,
  ) {
    final scheme = prism.Theme.of(context).colorScheme;
    final inset = prism.SurfaceLevel.block.colorOf(scheme);
    final shown = math.min(filtered.length, _visibleLimit);
    final hasMore = shown < filtered.length;
    return NotificationListener<ScrollNotification>(
      onNotification: (n) => _handleScroll(n, filtered.length),
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            sliver: prism.SliverPrismList(
              gap: 8,
              addAutomaticKeepAlives: false,
              itemCount: shown,
              itemBuilder: (context, index) {
                final row = filtered[index];
                final meta = row['metadata'] as Json? ?? {};
                final id = row['id'] as String;
                final title = _targetTitle(row);
                final chains = (row['chains'] as List? ?? []).reversed.join(
                  ' → ',
                );
                final rule = [
                  row['rule'],
                  row['rulePayload'],
                ].where((e) => e != null && e != '').join(' · ');
                final speed = _closedTab ? null : data?.speeds[id];
                final network = '${meta['network'] ?? ''}'.toUpperCase();
                final process = '${meta['process'] ?? ''}';
                final age = formatDurationSince(row['start']);
                final total =
                    '↑ ${dashboardTraffic(number(row['upload']))} · ↓ ${dashboardTraffic(number(row['download']))}';
                final rate = speed == null
                    ? null
                    : '↑ ${dashboardTraffic(speed.up)}/s · ↓ ${dashboardTraffic(speed.down)}/s';
                return prism.Card(
                  radius: prism.AppCorner.xl,
                  fill: prism.SurfaceLevel.card.colorOf(scheme),
                  onPressed: () => _openDetails(row, speed),
                  padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 6,
                          children: [
                            Row(
                              spacing: 6,
                              children: [
                                if (network.isNotEmpty)
                                  prism.TonalChip(
                                    label: network,
                                    color: network == 'TCP'
                                        ? scheme.primaryContainer
                                        : scheme.secondaryContainer,
                                    foregroundColor: network == 'TCP'
                                        ? scheme.onPrimaryContainer
                                        : scheme.onSecondaryContainer,
                                  ),
                                Expanded(
                                  child: Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: prism.AppTextStyle.subheadline.of(
                                      context,
                                      emphasized: true,
                                    ),
                                  ),
                                ),
                                if (age.isNotEmpty)
                                  Text(
                                    age,
                                    style: prism.AppTextStyle.caption1
                                        .of(context)
                                        .toTabular
                                        .copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                              ],
                            ),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                if (rule.isNotEmpty)
                                  prism.TonalChip(
                                    label: rule,
                                    color: inset,
                                    foregroundColor: scheme.onSurfaceVariant,
                                  ),
                                if (chains.isNotEmpty)
                                  prism.TonalChip(
                                    label: chains,
                                    color: scheme.primaryContainer.withValues(
                                      alpha: .65,
                                    ),
                                    foregroundColor: scheme.onPrimaryContainer,
                                  ),
                                if (process.isNotEmpty)
                                  prism.TonalChip(
                                    label: process,
                                    color: inset,
                                    foregroundColor: scheme.onSurfaceVariant,
                                  ),
                              ],
                            ),
                            Text(
                              rate == null ? total : '$rate  ·  $total',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: prism.AppTextStyle.caption1
                                  .of(context)
                                  .toTabular
                                  .copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      if (!_closedTab)
                        prism.IconButton(
                          tooltip: '关闭连接 $title',
                          onPressed: _closing.contains(id)
                              ? null
                              : () => _close(id),
                          icon: _closing.contains(id)
                              ? const prism.ActivityIndicator(size: 16)
                              : const prism.GlyphIcon(
                                  AppGlyphs.close,
                                  size: 16,
                                ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          if (hasMore)
            SliverToBoxAdapter(
              child: _lazyFooter(
                context,
                shown: shown,
                total: filtered.length,
                onLoadMore: () =>
                    setState(() => _visibleLimit += _connPageSize),
              ),
            )
          else
            const SliverToBoxAdapter(child: SizedBox(height: 12)),
        ],
      ),
    );
  }

  Widget _buildTable(
    BuildContext context,
    List<Json> filtered,
    Connections? data,
  ) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const inset = 12.0;
          final widths = prism.tableColumnWidths(
            _connTableColumns,
            (constraints.maxWidth - inset * 2).clamp(0, double.infinity),
            _columnOverrides,
          );
          final headerStyle = prism.AppTextStyle.caption1
              .of(context, emphasized: true)
              .copyWith(color: scheme.onSurfaceVariant);
          final cellStyle = prism.AppTextStyle.footnote.of(context);
          final numStyle = prism.AppTextStyle.caption1
              .of(context)
              .toTabular
              .copyWith(color: scheme.onSurfaceVariant);
          return Column(
            children: [
              Container(
                decoration: ShapeDecoration(
                  color: prism.SurfaceLevel.block.colorOf(scheme),
                  shape: prism.AppShape.all(DashboardCorner.tableHeader),
                ),
                child: prism.TableColumnResizer(
                  columns: _connTableColumns,
                  widths: widths,
                  onResize: (boundary, delta) => setState(() {
                    _columnOverrides = prism.resizedTableColumns(
                      _connTableColumns,
                      widths,
                      _columnOverrides,
                      boundary,
                      delta,
                    );
                  }),
                  onResizeEnd: () {},
                  onReset: () => setState(() => _columnOverrides = const {}),
                  child: prism.TableCells(
                    columns: _connTableColumns,
                    widths: widths,
                    height: 36,
                    inset: inset,
                    cells: [
                      for (final col in _connTableColumns)
                        Text(
                          col.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: headerStyle,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) => _handleScroll(n, filtered.length),
                  child: CustomScrollView(
                    slivers: [
                      prism.SliverPrismList(
                        gap: 4,
                        addAutomaticKeepAlives: false,
                        itemCount: math.min(filtered.length, _visibleLimit),
                        itemBuilder: (context, index) {
                          final row = filtered[index];
                          final id = row['id'] as String;
                          final title = _targetTitle(row);
                          final meta = row['metadata'] as Json? ?? {};
                          final network = '${meta['network'] ?? ''}'
                              .toUpperCase();
                          final chains = (row['chains'] as List? ?? []).reversed
                              .join(' → ');
                          final rule = [
                            row['rule'],
                            row['rulePayload'],
                          ].where((e) => e != null && e != '').join(' · ');
                          final speed = _closedTab ? null : data?.speeds[id];
                          final rateText = speed == null
                              ? '—'
                              : '↑${dashboardTraffic(speed.up)}/s ↓${dashboardTraffic(speed.down)}/s';
                          final totalText =
                              '↑${dashboardTraffic(number(row['upload']))} ↓${dashboardTraffic(number(row['download']))}';
                          final age = formatDurationSince(row['start']);
                          return prism.Card(
                            radius: prism.AppCorner.lg,
                            fill: prism.SurfaceLevel.card.colorOf(scheme),
                            onPressed: () => _openDetails(row, speed),
                            child: prism.TableCells(
                              columns: _connTableColumns,
                              widths: widths,
                              height: 46,
                              inset: inset,
                              cells: [
                                Row(
                                  spacing: 6,
                                  children: [
                                    if (network.isNotEmpty)
                                      prism.TonalChip(
                                        label: network,
                                        color: network == 'TCP'
                                            ? scheme.primaryContainer
                                            : scheme.secondaryContainer,
                                        foregroundColor: network == 'TCP'
                                            ? scheme.onPrimaryContainer
                                            : scheme.onSecondaryContainer,
                                      ),
                                    Expanded(
                                      child: Text(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: cellStyle,
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  rule.isEmpty ? '—' : rule,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: numStyle,
                                ),
                                Text(
                                  chains.isEmpty ? '—' : chains,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: cellStyle.copyWith(
                                    color: scheme.primary,
                                  ),
                                ),
                                Text(
                                  rateText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: numStyle,
                                ),
                                Text(
                                  totalText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: numStyle,
                                ),
                                Text(
                                  age.isEmpty ? '—' : age,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: numStyle,
                                ),
                                if (_closedTab)
                                  const SizedBox.shrink()
                                else
                                  prism.IconButton(
                                    tooltip: '关闭连接 $title',
                                    onPressed: _closing.contains(id)
                                        ? null
                                        : () => _close(id),
                                    icon: _closing.contains(id)
                                        ? const prism.ActivityIndicator(
                                            size: 14,
                                          )
                                        : const prism.GlyphIcon(
                                            AppGlyphs.close,
                                            size: 15,
                                          ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                      if (_visibleLimit < filtered.length)
                        SliverToBoxAdapter(
                          child: _lazyFooter(
                            context,
                            shown: _visibleLimit,
                            total: filtered.length,
                            onLoadMore: () =>
                                setState(() => _visibleLimit += _connPageSize),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class RulesPage extends ConsumerStatefulWidget {
  const RulesPage({super.key, required this.header, this.searchTrigger = 0});
  final PageHeaderBuilder header;
  final int searchTrigger;

  @override
  ConsumerState<RulesPage> createState() => _RulesPageState();
}

class _RulesPageState extends ConsumerState<RulesPage> {
  static const _sections = ['规则', 'Rule Provider'];
  int _section = 0;
  bool _searching = false;
  String _query = '';
  String? _type;

  @override
  void didUpdateWidget(RulesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searchTrigger != oldWidget.searchTrigger) {
      setState(() => _searching = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final rulesData = ref.watch(rulesProvider);
    final allRules = objects(rulesData.value?['rules']);
    final types =
        allRules.map((row) => row['type'] as String?).nonNulls.toSet().toList()
          ..sort();
    final activeType = types.contains(_type) ? _type : null;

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
                  for (final (i, label) in _sections.indexed)
                    prism.PopupMenuItem(
                      label: label,
                      checked: _section == i,
                      glyph: i == 0 ? AppGlyphs.rules : AppGlyphs.resources,
                      onPressed: () => setState(() => _section = i),
                    ),
                ],
              ),
            ),
          ),
          [
            prism.IconButton(
              tooltip: _searching ? '结束搜索' : '搜索规则',
              icon: prism.GlyphIcon(
                _searching ? AppGlyphs.close : AppGlyphs.search,
              ),
              onPressed: () => setState(() {
                _searching = !_searching;
                if (!_searching) _query = '';
              }),
            ),
            if (_section == 0 && types.isNotEmpty)
              prism.PopupAnchor(
                targetBuilder: (open) => prism.IconButton(
                  tooltip: '按规则类型筛选',
                  onPressed: open,
                  icon: prism.GlyphIcon(
                    AppGlyphs.filter,
                    color: activeType != null ? scheme.primary : null,
                  ),
                ),
                popupBuilder: (_) => prism.PopupMenu(
                  items: [
                    prism.PopupMenuItem(
                      label: '全部类型',
                      detail: '${allRules.length}',
                      checked: activeType == null,
                      onPressed: () => setState(() => _type = null),
                    ),
                    for (final t in types)
                      prism.PopupMenuItem(
                        label: t,
                        detail:
                            '${allRules.where((r) => r['type'] == t).length}',
                        checked: activeType == t,
                        onPressed: () => setState(() => _type = t),
                      ),
                  ],
                ),
              ),
            prism.IconButton(
              tooltip: '刷新规则',
              icon: const prism.GlyphIcon(AppGlyphs.refresh),
              onPressed: () {
                ref.invalidate(rulesProvider);
                ref.invalidate(providersProvider('rules'));
              },
            ),
          ],
        ),
        if (_searching)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: prism.SearchField(
              autofocus: true,
              hintText: '搜索规则内容、类型、目标策略或提供者',
              fill: prism.SurfaceLevel.block.colorOf(scheme),
              onChanged: (q) => setState(() => _query = q.trim().toLowerCase()),
            ),
          ),
        Expanded(
          child: _section == 0
              ? _RulesView(query: _query, type: activeType)
              : ProviderList(kind: 'rules', ruleQuery: _query),
        ),
      ],
    );
  }
}

class _RulesView extends ConsumerStatefulWidget {
  const _RulesView({required this.query, required this.type});
  final String query;
  final String? type;

  @override
  ConsumerState<_RulesView> createState() => _RulesViewState();
}

class _RulesViewState extends ConsumerState<_RulesView> {
  bool _ready = false;
  Timer? _readyTimer;
  int _visibleLimit = _rulePageSize;

  @override
  void initState() {
    super.initState();
    _readyTimer = Timer(_pageTransitionDelay, () {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  void didUpdateWidget(_RulesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query || oldWidget.type != widget.type) {
      _visibleLimit = _rulePageSize;
    }
  }

  @override
  void dispose() {
    _readyTimer?.cancel();
    super.dispose();
  }

  (Color, Color) _proxyColors(prism.ColorScheme scheme, String proxy) {
    final upper = proxy.toUpperCase();
    if (upper == 'DIRECT') {
      return (scheme.successContainer, scheme.onSuccessContainer);
    }
    if (upper.startsWith('REJECT') || upper == 'PASS') {
      return (scheme.errorContainer, scheme.onErrorContainer);
    }
    return (scheme.primaryContainer, scheme.onPrimaryContainer);
  }

  @override
  Widget build(BuildContext context) {
    final ready = _ready || MediaQuery.disableAnimationsOf(context);
    if (!ready) {
      return const Center(child: prism.ActivityIndicator.page());
    }
    final scheme = prism.Theme.of(context).colorScheme;
    final inset = prism.SurfaceLevel.block.colorOf(scheme);
    return DataView(
      ref.watch(rulesProvider),
      retry: () => ref.invalidate(rulesProvider),
      builder: (data) {
        final rules = objects(data['rules']);
        final filtered = rules.indexed
            .where(
              (e) =>
                  (widget.type == null || widget.type == e.$2['type']) &&
                  ruleMatches(e.$2, widget.query),
            )
            .toList();
        final shown = math.min(filtered.length, _visibleLimit);
        final hasMore = shown < filtered.length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  prism.TonalChip(
                    label: '${filtered.length} / ${rules.length} 条规则',
                    color: inset,
                    foregroundColor: scheme.onSurfaceVariant,
                  ),
                  if (widget.type != null)
                    prism.TonalChip(
                      label: '类型：${widget.type}',
                      color: scheme.primaryContainer,
                      foregroundColor: scheme.onPrimaryContainer,
                    ),
                ],
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? const PageMessage('没有匹配的规则', glyph: AppGlyphs.rules)
                  : NotificationListener<ScrollNotification>(
                      onNotification: (n) {
                        if (hasMore &&
                            n.metrics.pixels >=
                                n.metrics.maxScrollExtent - 280) {
                          setState(() => _visibleLimit += _rulePageSize);
                        }
                        return false;
                      },
                      child: CustomScrollView(
                        slivers: [
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                            sliver: prism.SliverPrismList(
                              gap: 6,
                              addAutomaticKeepAlives: false,
                              itemCount: shown,
                              itemBuilder: (context, index) {
                                final (order, rule) = filtered[index];
                                final payload = '${rule['payload'] ?? ''}';
                                final ruleType = '${rule['type'] ?? ''}';
                                final proxy = '${rule['proxy'] ?? ''}';
                                final size = rule['size'];
                                final extra = rule['extra'] as Json?;
                                final hitCount = extra?['hitCount'];
                                final (pBg, pFg) = _proxyColors(scheme, proxy);
                                return prism.Card(
                                  radius: prism.AppCorner.lg,
                                  fill: prism.SurfaceLevel.card.colorOf(scheme),
                                  inert: true,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  child: Row(
                                    spacing: 12,
                                    children: [
                                      SizedBox(
                                        width: 36,
                                        child: Text(
                                          '${order + 1}',
                                          textAlign: TextAlign.right,
                                          style: prism.AppTextStyle.caption1
                                              .of(context)
                                              .toTabular
                                              .copyWith(
                                                color: scheme.onSurfaceVariant,
                                              ),
                                        ),
                                      ),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          spacing: 5,
                                          children: [
                                            Text(
                                              payload.isEmpty
                                                  ? ruleType
                                                  : payload,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: prism
                                                  .AppTextStyle
                                                  .subheadline
                                                  .of(
                                                    context,
                                                    emphasized: true,
                                                  ),
                                            ),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 4,
                                              children: [
                                                if (ruleType.isNotEmpty)
                                                  prism.TonalChip(
                                                    label: ruleType,
                                                    color: inset,
                                                    foregroundColor:
                                                        scheme.onSurfaceVariant,
                                                  ),
                                                if (size is num && size > 0)
                                                  prism.TonalChip(
                                                    label: '$size 条',
                                                    color: inset,
                                                    foregroundColor:
                                                        scheme.onSurfaceVariant,
                                                  ),
                                                if (hitCount is num &&
                                                    hitCount > 0)
                                                  prism.TonalChip(
                                                    label: '命中 $hitCount',
                                                    color: inset,
                                                    foregroundColor:
                                                        scheme.onSurfaceVariant,
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (proxy.isNotEmpty)
                                        prism.TonalChip(
                                          label: proxy,
                                          color: pBg,
                                          foregroundColor: pFg,
                                        ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                          if (hasMore)
                            SliverToBoxAdapter(
                              child: _lazyFooter(
                                context,
                                shown: shown,
                                total: filtered.length,
                                onLoadMore: () => setState(
                                  () => _visibleLimit += _rulePageSize,
                                ),
                              ),
                            )
                          else
                            const SliverToBoxAdapter(
                              child: SizedBox(height: 12),
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

const _logLevels = ['debug', 'info', 'warning', 'error'];

class LogsPage extends ConsumerStatefulWidget {
  const LogsPage({super.key, required this.header, this.searchTrigger = 0});
  final PageHeaderBuilder header;
  final int searchTrigger;

  @override
  ConsumerState<LogsPage> createState() => _LogsPageState();
}

typedef _LogEntry = ({String type, String payload, DateTime time});

class _LogsPageState extends ConsumerState<LogsPage> {
  final _entries = ListQueue<_LogEntry>();
  final _pending = <_LogEntry>[];
  StreamSubscription<Json?>? _subscription;
  Timer? _readyTimer;
  Timer? _flushTimer;
  bool _ready = false;
  bool _paused = false;
  bool _reconnecting = false;
  bool _searching = false;
  String _query = '';
  String _streamLevel = readSetting('logStreamLevel') ?? 'info';
  String? _filterLevel;
  int _visibleLimit = _logPageSize;

  @override
  void initState() {
    super.initState();
    if (!_logLevels.contains(_streamLevel)) _streamLevel = 'info';
    _readyTimer = Timer(_pageTransitionDelay, () {
      if (!mounted) return;
      setState(() => _ready = true);
      if (!_paused) _listen();
    });
  }

  @override
  void didUpdateWidget(LogsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searchTrigger != oldWidget.searchTrigger) {
      setState(() => _searching = true);
    }
  }

  void _scheduleFlush() {
    _flushTimer ??= Timer(_logBatchInterval, _flushPending);
  }

  void _flushPending() {
    _flushTimer = null;
    if (!mounted || _pending.isEmpty) return;
    setState(() {
      _reconnecting = false;
      for (final entry in _pending) {
        if (_entries.length == 500) _entries.removeFirst();
        _entries.add(entry);
      }
      _pending.clear();
    });
  }

  void _listen() {
    unawaited(_subscription?.cancel());
    _subscription = null;
    final api = ref.read(onlineClientProvider);
    _subscription = api
        ?.foregroundUpdates('logs', query: {'level': _streamLevel})
        .listen((data) {
          if (!mounted) return;
          if (data == null) {
            if (!_reconnecting) setState(() => _reconnecting = true);
          } else if (!_paused) {
            final message = '${data['payload'] ?? ''}';
            _pending.add((
              type: '${data['type'] ?? 'info'}'.toLowerCase(),
              payload: message.length > 4096
                  ? '${message.substring(0, 4096)}…'
                  : message,
              time: DateTime.now(),
            ));
            if (_pending.length > 500) {
              _pending.removeRange(0, _pending.length - 500);
            }
            _scheduleFlush();
          }
        });
  }

  void _changeStreamLevel(String level) {
    if (level == _streamLevel) return;
    setState(() {
      _streamLevel = level;
      _visibleLimit = _logPageSize;
    });
    writeSetting('logStreamLevel', level);
    if (_ready && !_paused) _listen();
  }

  @override
  void dispose() {
    _readyTimer?.cancel();
    _flushTimer?.cancel();
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  (Color, Color) _levelColors(prism.ColorScheme scheme, String type) =>
      switch (type) {
        'error' => (scheme.errorContainer, scheme.onErrorContainer),
        'warning' => (scheme.warningContainer, scheme.onWarningContainer),
        'info' => (scheme.primaryContainer, scheme.onPrimaryContainer),
        _ => (
          prism.SurfaceLevel.block.colorOf(scheme),
          scheme.onSurfaceVariant,
        ),
      };

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    final filtered = _entries
        .where(
          (e) =>
              (_filterLevel == null || e.type == _filterLevel) &&
              matches(_query, [e.payload, e.type]),
        )
        .toList();
    return Column(
      children: [
        widget.header(
          Text(
            '日志',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: prism.AppTextStyle.title2.of(context, emphasized: true),
          ),
          [
            prism.IconButton(
              tooltip: _searching ? '结束搜索' : '搜索日志',
              icon: prism.GlyphIcon(
                _searching ? AppGlyphs.close : AppGlyphs.search,
              ),
              onPressed: () => setState(() {
                _searching = !_searching;
                if (!_searching) _query = '';
              }),
            ),
            prism.PopupAnchor(
              targetBuilder: (open) => prism.IconButton(
                tooltip: '订阅日志等级：$_streamLevel',
                onPressed: open,
                icon: const prism.GlyphIcon(AppGlyphs.filter),
              ),
              popupBuilder: (_) => prism.PopupMenu(
                items: [
                  for (final level in _logLevels)
                    prism.PopupMenuItem(
                      label: '订阅等级：${level.toUpperCase()}',
                      checked: _streamLevel == level,
                      onPressed: () => _changeStreamLevel(level),
                    ),
                ],
              ),
            ),
            prism.IconButton(
              tooltip: _paused ? '恢复日志' : '暂停日志',
              onPressed: () {
                setState(() => _paused = !_paused);
                if (_paused) {
                  _pending.clear();
                  unawaited(_subscription?.cancel());
                  _subscription = null;
                } else if (_ready) {
                  _listen();
                }
              },
              icon: Icon(
                _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                size: 20,
                color: _paused ? scheme.primary : null,
              ),
            ),
            prism.IconButton(
              tooltip: '清空显示日志',
              onPressed: _entries.isEmpty && _pending.isEmpty
                  ? null
                  : () => setState(() {
                      _pending.clear();
                      _entries.clear();
                      _visibleLimit = _logPageSize;
                    }),
              icon: const prism.GlyphIcon(AppGlyphs.clearAll),
            ),
          ],
        ),
        if (_searching)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: prism.SearchField(
              autofocus: true,
              hintText: '搜索日志内容',
              fill: prism.SurfaceLevel.block.colorOf(scheme),
              onChanged: (q) => setState(() {
                _query = q.trim().toLowerCase();
                _visibleLimit = _logPageSize;
              }),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const ClampingScrollPhysics(),
                  child: Row(
                    spacing: 6,
                    children: [
                      prism.Chip(
                        label: '全部 (${_entries.length})',
                        selected: _filterLevel == null,
                        onPressed: () => setState(() {
                          _filterLevel = null;
                          _visibleLimit = _logPageSize;
                        }),
                      ),
                      for (final lv in _logLevels)
                        prism.Chip(
                          label: lv.toUpperCase(),
                          selected: _filterLevel == lv,
                          onPressed: () => setState(() {
                            _filterLevel = _filterLevel == lv ? null : lv;
                            _visibleLimit = _logPageSize;
                          }),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_paused || _reconnecting)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: prism.TonalChip(
              label: _paused ? '日志已暂停，暂停期间的日志不会保留' : '日志流正在重连…',
              color: scheme.warningContainer,
              foregroundColor: scheme.onWarningContainer,
            ),
          ),
        Expanded(
          child: !_ready
              ? const Center(child: prism.ActivityIndicator.page())
              : filtered.isEmpty
              ? const PageMessage('暂无匹配的实时日志', glyph: AppGlyphs.logs)
              : NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (_visibleLimit < filtered.length &&
                        n.metrics.pixels >= n.metrics.maxScrollExtent - 280) {
                      setState(() => _visibleLimit += _logPageSize);
                    }
                    return false;
                  },
                  child: CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                        sliver: prism.SliverPrismList(
                          gap: 6,
                          addAutomaticKeepAlives: false,
                          itemCount: math.min(filtered.length, _visibleLimit),
                          itemBuilder: (context, index) {
                            final log = filtered[filtered.length - 1 - index];
                            final (bg, fg) = _levelColors(scheme, log.type);
                            return prism.Card(
                              radius: prism.AppCorner.lg,
                              fill: prism.SurfaceLevel.card.colorOf(scheme),
                              inert: true,
                              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 10,
                                children: [
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 4,
                                    children: [
                                      prism.TonalChip(
                                        label: log.type.toUpperCase(),
                                        color: bg,
                                        foregroundColor: fg,
                                      ),
                                      Text(
                                        formatClockTime(log.time),
                                        style: prism.AppTextStyle.caption2
                                            .of(context)
                                            .toTabular
                                            .copyWith(
                                              color: scheme.onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ),
                                  Expanded(
                                    child: ThemeCodeBlock(text: log.payload),
                                  ),
                                  prism.IconButton(
                                    tooltip: '复制日志',
                                    icon: const prism.GlyphIcon(
                                      AppGlyphs.copy,
                                      size: 15,
                                    ),
                                    onPressed: () {
                                      Clipboard.setData(
                                        ClipboardData(text: log.payload),
                                      );
                                      showFeedback(
                                        context,
                                        '已复制日志',
                                        level: prism.BannerLevel.success,
                                      );
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      if (_visibleLimit < filtered.length)
                        SliverToBoxAdapter(
                          child: _lazyFooter(
                            context,
                            shown: _visibleLimit,
                            total: filtered.length,
                            onLoadMore: () =>
                                setState(() => _visibleLimit += _logPageSize),
                          ),
                        )
                      else
                        const SliverToBoxAdapter(child: SizedBox(height: 12)),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}
