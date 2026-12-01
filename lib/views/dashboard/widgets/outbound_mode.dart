import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../../state.dart';
import '../../../ui/icons/app_glyphs.dart';
import '../../common.dart';
import '../layout.dart';
import '../style.dart';
import 'card.dart';

/// FlClash's connected mode controls, backed by the external /configs API.
class OutboundModeCard extends ConsumerStatefulWidget {
  const OutboundModeCard({super.key});
  @override
  ConsumerState<OutboundModeCard> createState() => _OutboundModeState();
}

class _OutboundModeState extends ConsumerState<OutboundModeCard> {
  bool _pending = false;

  Future<void> _change(String mode) async {
    final api = ref.read(onlineClientProvider);
    if (api == null ||
        _pending ||
        ref.read(configProvider).value?['mode'] == mode) {
      return;
    }
    setState(() => _pending = true);
    await runAction(context, () async {
      await api.request(['configs'], method: 'PATCH', body: {'mode': mode});
      if (mounted) ref.invalidate(configProvider);
    });
    if (mounted) setState(() => _pending = false);
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(onlineClientProvider) == null) return const SizedBox.shrink();
    final config = ref.watch(configProvider);
    final mode = config.value?['mode'];
    if (mode == null) return const SizedBox.shrink();
    const modes = [
      ('rule', '规则', AppGlyphs.rules),
      ('global', '全局', AppGlyphs.proxies),
      ('direct', '直连', AppGlyphs.target),
    ];
    final density = DashboardDensityScope.of(context);
    final desktop = density.isDesktop;
    final scale = DashboardDensityScope.scaleOf(context);
    final outer = desktop ? dashboardCardRadius(density) - 8 : 26.0;
    final buttons = ConnectedButtonGroup(
      children: [
        for (final (i, item) in modes.indexed)
          Expanded(
            child: ConnectedButton(
              selected: item.$1 == mode,
              first: i == 0,
              last: i == modes.length - 1,
              outer: outer,
              inner: desktop ? 10 : 12,
              background: DashboardColors.of(context).tone,
              semanticLabel: '${item.$2}模式',
              onTap: () => _change(item.$1),
              builder: (color) {
                final icon = GlyphIcon(item.$3, size: 18, color: color);
                final label = Text(
                  item.$2,
                  maxLines: 1,
                  style: AppTextStyle.footnote
                      .of(context, emphasized: true)
                      .copyWith(color: color),
                );
                return SizedBox(
                  height: (desktop ? 44 : 52) * scale,
                  child: desktop
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          spacing: 6,
                          children: [
                            icon,
                            Flexible(child: label),
                          ],
                        )
                      : Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          spacing: 2,
                          children: [icon, label],
                        ),
                );
              },
            ),
          ),
      ],
    );
    const header = DashboardCardHeader(title: '出站模式', glyph: AppGlyphs.split);
    return DashboardCard(
      padding: desktop ? const EdgeInsets.fromLTRB(22, 8, 8, 8) : null,
      child: desktop
          ? Row(
              spacing: 16,
              children: [
                const SizedBox(width: 110, child: header),
                Expanded(child: buttons),
              ],
            )
          : Column(spacing: 12, children: [header, buttons]),
    );
  }
}
