import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:prism_ui/shapes/shapes.dart';

import '../../../state.dart';
import '../../../ui/icons/app_glyphs.dart';
import '../layout.dart';
import '../style.dart';
import 'card.dart';
import 'details.dart';

/// The external-controller counterpart of FlClash's current outbound card.
/// The badge opens controller settings; it is not a core start/stop switch.
class ControllerStatusCard extends ConsumerWidget {
  const ControllerStatusCard({super.key, required this.edit});
  final VoidCallback edit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(activeControllerProvider);
    final version = ref.watch(versionProvider);
    final live = ref.watch(
      trafficProvider.select((v) => v.value?.live == true),
    );
    final online = ref.watch(onlineClientProvider) != null;
    final density = DashboardDensityScope.of(context);
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    final state = live && online
        ? '已连接'
        : version.isLoading
        ? '连接中'
        : online
        ? '等待实时数据'
        : '未连接';
    final inset = dashboardCardPadding(density);
    return DashboardCard(
      padding: EdgeInsets.zero,
      onTap: edit,
      semanticLabel: '编辑 Controller',
      clipBehavior: Clip.antiAlias,
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          Positioned(
            right: -54,
            top: -54,
            child: ShapeBadge(
              shape: MaterialShapes.cookie12Sided,
              color: Color.alphaBlend(
                scheme.primary.withValues(alpha: .09),
                colors.card,
              ),
              size: 210,
              rotation: .52,
            ),
          ),
          Padding(
            padding: inset,
            child: Row(
              spacing: 12,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      DashboardCardHeader(
                        glyph: AppGlyphs.status,
                        title: '状态',
                        leading: [
                          DashboardChip(
                            label: state,
                            tone: online && live
                                ? DashboardChipTone.ok
                                : version.hasError
                                ? DashboardChipTone.warn
                                : DashboardChipTone.idle,
                            dot: online && live,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        controller.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DashboardText.figure(
                          context,
                          AppTextStyle.title1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        controller.address,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DashboardText.label(context),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        version.hasError
                            ? '${version.error}'
                            : '内核版本  ${online ? '${version.value!.version}${version.value!.meta ? ' (Meta)' : ''}' : '—'}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: DashboardText.label(
                          context,
                          color: version.hasError ? colors.warn : null,
                        ),
                      ),
                    ],
                  ),
                ),
                ShapeBadge(
                  shape: MaterialShapes.cookie9Sided,
                  size: density.isDesktop ? 62 : 50,
                  color: scheme.primaryContainer,
                  child: GlyphIcon(
                    AppGlyphs.link,
                    size: 26,
                    color: scheme.onPrimaryContainer,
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
