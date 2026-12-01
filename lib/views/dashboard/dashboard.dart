import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart';

import '../../state.dart';
import '../../ui/icons/app_glyphs.dart';
import 'layout.dart';
import 'style.dart';
import 'widgets/card.dart';
import 'widgets/traffic.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key, required this.editController});
  final VoidCallback editController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(versionProvider);
    final controller = ref.watch(activeControllerProvider);
    final live = ref.watch(
      trafficProvider.select((v) => v.value?.live ?? false),
    );
    final connections = ref.watch(
      connectionProvider.select(
        (v) => v.value?.live == true ? v.value!.rows.length : null,
      ),
    );
    final memory =
        ref.watch(memoryProvider).value ??
        ref.watch(connectionProvider.select((v) => v.value?.memory));
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.clamp(0.0, 1320.0);
        final density = DashboardDensity.of(Size(width, constraints.maxHeight));
        final desktop = density.isDesktop;
        final padding = desktop
            ? 20.0
            : dashboardMobileSideOf(constraints.maxWidth);
        final contentWidth = desktop
            ? width - 2 * padding
            : constraints.maxWidth - 2 * padding;
        final columns = desktop ? dashboardColumnsOf(contentWidth) : 2;
        final tileWidth = (contentWidth - 12 * (columns - 1)) / columns;
        final colors = DashboardColors.of(context);
        return DashboardDensityScope(
          density: density,
          scale: MediaQuery.textScalerOf(context).scale(1),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(padding, 12, padding, 24),
            child: Center(
              child: SizedBox(
                width: contentWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    DashboardCard(
                      onTap: editController,
                      semanticLabel: '编辑 Controller',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 8,
                        children: [
                          DashboardCardHeader(
                            glyph: AppGlyphs.link,
                            title: 'Mihomo Controller',
                            chevron: true,
                          ),
                          Text(
                            controller.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DashboardText.rowTitle(context),
                          ),
                          Text(
                            controller.address,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DashboardText.label(context),
                          ),
                          Text(
                            version.isLoading
                                ? '正在连接…'
                                : version.hasError
                                ? '${version.error}'
                                : live
                                ? '已连接 · ${version.value}'
                                : 'API 已连接 · 等待流量流 · ${version.value}',
                            style: DashboardText.label(
                              context,
                              color: live ? colors.ok : colors.warn,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (desktop)
                      const Row(
                        spacing: 12,
                        children: [
                          Expanded(
                            child: SpeedCard(
                              direction: TrafficDirection.upload,
                            ),
                          ),
                          Expanded(
                            child: SpeedCard(
                              direction: TrafficDirection.download,
                            ),
                          ),
                        ],
                      )
                    else
                      const NetworkSpeedCard(),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        SizedBox(
                          width: tileWidth,
                          child: _Metric(
                            glyph: AppGlyphs.connections,
                            title: '活跃连接',
                            value: connections == null
                                ? '—'
                                : dashboardCount(connections),
                          ),
                        ),
                        if (memory != null)
                          SizedBox(
                            width: tileWidth,
                            child: _Metric(
                              glyph: AppGlyphs.memory,
                              title: '内存占用',
                              value: dashboardTraffic(memory),
                            ),
                          ),
                        SizedBox(
                          width: tileWidth,
                          child: _Metric(
                            glyph: AppGlyphs.settings,
                            title: '内核版本',
                            value: version.hasError || version.isLoading
                                ? '—'
                                : version.value ?? '—',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.glyph,
    required this.title,
    required this.value,
  });
  final Glyph glyph;
  final String title;
  final String value;
  @override
  Widget build(BuildContext context) => DashboardCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        DashboardCardHeader(glyph: glyph, title: title),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DashboardText.rowTitle(context),
        ),
      ],
    ),
  );
}
