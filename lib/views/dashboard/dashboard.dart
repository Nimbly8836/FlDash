import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'layout.dart';
import 'widgets/outbound_mode.dart';
import 'widgets/status.dart';
import 'widgets/summary.dart';
import 'widgets/traffic.dart';

class DashboardPage extends StatelessWidget {
  const DashboardPage({
    super.key,
    required this.editController,
    required this.openConnections,
    required this.openGroups,
  });
  final VoidCallback editController;
  final VoidCallback openConnections;
  final VoidCallback openGroups;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = math.max(1.0, MediaQuery.textScalerOf(context).scale(1));
      final room = constraints.biggest / scale;
      final density = DashboardDensity.of(room);
      final desktop = density.isDesktop;
      final wide = desktop && dashboardColumnsOf(room.width) == 4;
      final padding = desktop
          ? 16.0
          : dashboardMobileSideOf(constraints.maxWidth);
      final topHeight = (density.isCompact ? 176 : 208) * scale;
      final status = ControllerStatusCard(edit: editController);
      final connections = ConnectionStatsCard(open: openConnections);
      final groups = ProxyGroupsSummaryCard(open: openGroups);
      const up = SpeedCard(direction: TrafficDirection.upload);
      const down = SpeedCard(direction: TrafficDirection.download);
      return DashboardDensityScope(
        density: density,
        scale: scale,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(padding, 8, padding, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  if (wide)
                    SizedBox(
                      height: topHeight,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 12,
                        children: [
                          Expanded(flex: 2, child: status),
                          const Expanded(child: up),
                          const Expanded(child: down),
                        ],
                      ),
                    )
                  else ...[
                    status,
                    if (desktop)
                      SizedBox(
                        height: topHeight,
                        child: const Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 12,
                          children: [
                            Expanded(child: up),
                            Expanded(child: down),
                          ],
                        ),
                      )
                    else
                      const NetworkSpeedCard(),
                  ],
                  const OutboundModeCard(),
                  if (desktop)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 12,
                      children: [
                        Expanded(child: connections),
                        Expanded(child: groups),
                      ],
                    )
                  else ...[
                    groups,
                    connections,
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
