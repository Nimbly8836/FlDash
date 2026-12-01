import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../../api/mihomo.dart';
import '../../../state.dart';
import '../../../ui/icons/app_glyphs.dart';
import '../../proxy_groups.dart';
import '../style.dart';
import 'card.dart';
import 'details.dart';

class ConnectionStatsCard extends ConsumerWidget {
  const ConnectionStatsCard({super.key, required this.open});
  final VoidCallback open;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(connectionProvider).value;
    final live = snapshot?.live == true;
    final rows = snapshot?.rows ?? [];
    final memory = ref.watch(memoryProvider).value ?? snapshot?.memory;
    int count(String network) => rows
        .where((r) => (r['metadata'] as Json?)?['network'] == network)
        .length;
    return DashboardCard(
      onTap: open,
      semanticLabel: '查看活跃连接',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          const DashboardCardHeader(
            glyph: AppGlyphs.connections,
            title: '连接统计',
            chevron: true,
          ),
          DashboardBlock(
            radius: DashboardCorner.block,
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                for (final (label, n) in [
                  ('活跃连接', rows.length),
                  ('TCP', count('tcp')),
                  ('UDP', count('udp')),
                ])
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          live ? dashboardCount(n) : '—',
                          maxLines: 1,
                          style: DashboardText.figure(
                            context,
                            AppTextStyle.title2,
                          ),
                        ),
                        Text(label, style: DashboardText.label(context)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (memory != null)
            Text(
              '内存占用  ${dashboardTraffic(memory)}',
              style: DashboardText.label(context),
            ),
        ],
      ),
    );
  }
}

class ProxyGroupsSummaryCard extends ConsumerWidget {
  const ProxyGroupsSummaryCard({super.key, required this.open});
  final VoidCallback open;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(onlineClientProvider) != null;
    final source = online ? ref.watch(proxiesProvider) : null;
    final entries = source?.value?['proxies'] as Json? ?? {};
    final groups = orderedProxyGroups(entries);
    return DashboardCard(
      onTap: open,
      semanticLabel: '查看策略组',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          DashboardCardHeader(
            glyph: AppGlyphs.nodeGroup,
            title: '策略组',
            chevron: true,
            trailing: [
              if (source?.hasValue == true)
                Text(
                  '${groups.length} 个组',
                  style: DashboardText.label(context),
                ),
            ],
          ),
          if (groups.isEmpty)
            Text(
              !online
                  ? '连接 Controller 后显示策略组'
                  : source!.isLoading
                  ? '正在读取…'
                  : source.hasError
                  ? '无法读取策略组'
                  : '没有策略组',
              style: DashboardText.label(context),
            ),
          for (final name in groups.take(3))
            DashboardBlock(
              radius: 16,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                spacing: 10,
                children: [
                  DashboardBlock(
                    radius: 10,
                    color: DashboardColors.of(context).tone2,
                    child: SizedBox.square(
                      dimension: 32,
                      child: Center(
                        child: Text(
                          name.characters.take(1).toString().toUpperCase(),
                          style: DashboardText.rowTitle(context),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DashboardText.rowTitle(context),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      '${entries[name]['now'] ?? '—'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DashboardText.label(context),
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
