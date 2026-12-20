import '../api/mihomo.dart';

List<String> proxyTerms(String text) => text
    .trim()
    .toLowerCase()
    .split(RegExp(r'\s+'))
    .where((s) => s.isNotEmpty)
    .toList();
bool proxyMatch(String name, List<String> terms) =>
    terms.isEmpty || terms.any(name.toLowerCase().contains);

enum NodeOrder {
  natural('原始顺序'),
  nameAsc('名称 ↑'),
  nameDesc('名称 ↓'),
  delayAsc('延迟 ↑'),
  delayDesc('延迟 ↓');

  const NodeOrder(this.label);
  final String label;
}

typedef ProxyNode = ({String name, Json details, String? provider});
typedef NodeKey = (String?, String);
NodeKey nodeKey(ProxyNode node) => (node.provider, node.name);
int? nodeDelay(ProxyNode node, Map<NodeKey, int> measured) {
  final value = measured[nodeKey(node)];
  if (value != null) return value;
  final history = node.details['history'] as List?;
  final delay = (history?.lastOrNull as Json?)?['delay'] as int?;
  return delay == 0 || node.details['alive'] == false ? -1 : delay;
}

List<ProxyNode> visibleNodes(
  Iterable<ProxyNode> nodes,
  List<String> terms,
  NodeOrder order,
  bool hideFailed,
  Map<NodeKey, int> measured,
) {
  final result = nodes
      .where(
        (n) =>
            proxyMatch(n.name, terms) &&
            (!hideFailed || nodeDelay(n, measured) != -1),
      )
      .toList();
  if (order == NodeOrder.natural) return result;
  final indices = {for (final (i, n) in result.indexed) nodeKey(n): i};
  int latency(ProxyNode n) {
    final d = nodeDelay(n, measured);
    if (d != null && d > 0) return d;
    return const {
          'Direct',
          'Reject',
          'Selector',
          'URLTest',
          'Fallback',
          'LoadBalance',
          'Pass',
          'Unknown',
        }.contains(n.details['type'])
        ? -1
        : 999999;
  }

  result.sort((a, b) {
    final c = switch (order) {
      NodeOrder.nameAsc => a.name.compareTo(b.name),
      NodeOrder.nameDesc => b.name.compareTo(a.name),
      NodeOrder.delayAsc => latency(a).compareTo(latency(b)),
      _ => latency(b).compareTo(latency(a)),
    };
    return c != 0 ? c : indices[nodeKey(a)]!.compareTo(indices[nodeKey(b)]!);
  });
  return result;
}

const connFields = ['入站类型', '来源 IP', '规则', '代理链', '进程', '出口节点', '网络', '出站类型'];
List<String> connectionValues(Json row, String field) {
  final m = row['metadata'] as Json? ?? {};
  final chains = (row['chains'] as List? ?? []).whereType<String>();
  if (field == '代理链') return chains.toList();
  final leaf = chains.firstOrNull ?? '';
  final value = switch (field) {
    '入站类型' => '${m['type'] ?? '—'}(${m['network'] ?? '—'})',
    '来源 IP' => m['sourceIP'],
    '规则' => [
      row['rule'],
      row['rulePayload'],
    ].where((s) => s != null && s != '').join(' :: '),
    '进程' => m['process'],
    '出口节点' => chains.firstOrNull,
    '网络' => m['network']?.toString().toUpperCase(),
    '出站类型' =>
      leaf == 'DIRECT'
          ? 'Direct'
          : leaf.startsWith('REJECT') || leaf == 'PASS'
          ? 'Reject'
          : 'Proxy',
    _ => null,
  };
  return [value == null || value == '' ? '—' : value.toString()];
}

bool ruleMatches(Json rule, String query) {
  if (query.isEmpty) return true;
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return [
    rule['payload'],
    rule['proxy'],
    rule['type'],
  ].any((v) => v != null && v.toString().toLowerCase().contains(q));
}

bool hasHiddenProxyGroups(Json entries) => entries.values.any(
  (v) => v is Json && v['all'] is List && v['hidden'] == true,
);

List<String> orderedProxyGroups(Json entries, {bool includeHidden = false}) {
  final groups = entries.entries
      .where(
        (e) =>
            e.value is Json &&
            e.value['all'] is List &&
            (includeHidden || e.value['hidden'] != true),
      )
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

List<String> resolveProxyChain(Json entries, String group) {
  final chain = <String>[];
  final seen = <String>{group};
  var current = entries[group] as Json?;
  while (current != null) {
    final now = current['now'] as String?;
    if (now == null || now.isEmpty || !seen.add(now)) break;
    chain.add(now);
    final next = entries[now];
    if (next is Json && next['all'] is List) {
      current = next;
    } else {
      break;
    }
  }
  return chain;
}

typedef ColumnFilters = Map<String, Set<String>>;
bool connectionMatches(
  Json row,
  String keyword,
  RegExp? hide,
  ColumnFilters filters, {
  String? skip,
}) {
  if (keyword.isEmpty && hide == null && filters.isEmpty) return true;
  final chains = connectionValues(row, '代理链');
  final rule = connectionValues(row, '规则').first;
  if (hide != null && [rule, ...chains].any(hide.hasMatch)) return false;
  final m = row['metadata'] as Json? ?? {};
  if (keyword.isNotEmpty &&
      ![
        m['host'],
        m['remoteDestination'],
        m['destinationIP'],
        m['destinationPort'],
        m['sourceIP'],
        m['sourcePort'],
        '${m['host']}:${m['destinationPort']}',
        '${m['sourceIP']}:${m['sourcePort']}',
        m['network'],
        m['type'],
        m['process'],
        m['processPath'],
        rule,
        chains.reversed.join(' → '),
        ...chains,
      ].any((v) => v != null && v.toString().toLowerCase().contains(keyword))) {
    return false;
  }
  return filters.entries.every(
    (f) =>
        f.key == skip ||
        f.value.isEmpty ||
        connectionValues(row, f.key).any(f.value.contains),
  );
}
