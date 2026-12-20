import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prism_ui/icons/icons.dart' as prism;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../api/mihomo.dart';
import '../state.dart';
import '../ui/format.dart';
import '../ui/icons/app_glyphs.dart';
import 'dashboard/style.dart';
import 'filtering.dart';

class DataView<T> extends StatelessWidget {
  const DataView(
    this.value, {
    super.key,
    required this.builder,
    required this.retry,
  });
  final AsyncValue<T> value;
  final Widget Function(T) builder;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => value.when(
    data: builder,
    loading: () => const Center(child: prism.ActivityIndicator.page()),
    error: (error, _) => PageMessage(
      '$error',
      glyph: AppGlyphs.warning,
      action: prism.FilledButton(onPressed: retry, child: const Text('重试')),
    ),
  );
}

class PageMessage extends StatelessWidget {
  const PageMessage(this.text, {super.key, this.action, this.glyph});
  final String text;
  final Widget? action;
  final prism.Glyph? glyph;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              if (glyph != null)
                Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: prism.SurfaceLevel.block.colorOf(scheme),
                    shape: prism.AppShape.all(16),
                  ),
                  child: prism.GlyphIcon(
                    glyph!,
                    size: 24,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              Text(
                text,
                textAlign: TextAlign.center,
                style: prism.AppTextStyle.subheadline
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
              ?action,
            ],
          ),
        ),
      ),
    );
  }
}

void showFeedback(
  BuildContext context,
  String message, {
  prism.BannerLevel level = prism.BannerLevel.info,
  VoidCallback? onTap,
}) {
  final banner = prism.BannerHost.maybeOf(context);
  if (banner != null) {
    banner.show(message, level: level, onTap: onTap);
    return;
  }
  ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text(message)));
}

Future<bool> showPrismConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = '取消',
  bool destructive = false,
}) async {
  final result = await prism.showFloatingDialog<bool>(
    context: context,
    child: prism.AlertDialog(
      title: title,
      destructive: destructive,
      actions: [
        prism.TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(cancelLabel),
        ),
        prism.TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
      child: Text(message),
    ),
  );
  return result == true;
}

bool matches(String query, Iterable<Object?> values) =>
    query.isEmpty ||
    values.any(
      (value) =>
          value != null && value.toString().toLowerCase().contains(query),
    );

Future<bool> runAction(
  BuildContext context,
  Future<void> Function() operation, {
  String? successMessage,
}) async {
  try {
    await operation();
    if (successMessage != null && context.mounted) {
      showFeedback(context, successMessage, level: prism.BannerLevel.success);
    }
    return true;
  } catch (error) {
    if (context.mounted) {
      showFeedback(context, '$error', level: prism.BannerLevel.error);
    }
    return false;
  }
}

class PrismCardSection extends StatelessWidget {
  const PrismCardSection({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.symmetric(horizontal: 12),
  });

  final List<Widget> children;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    if (children.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: ClipRSuperellipse(
        borderRadius: prism.AppRadius.xl,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: prism.SurfaceLevel.card.colorOf(scheme),
            shape: prism.AppShape.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, child) in children.indexed) ...[
                if (i > 0)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: prism.Divider(height: 1),
                  ),
                child,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class ProviderList extends ConsumerStatefulWidget {
  const ProviderList({
    super.key,
    required this.kind,
    this.terms = const [],
    this.ruleQuery = '',
    this.filterNodes,
    this.nodeGridBuilder,
  });
  final String kind, ruleQuery;
  final List<String> terms;
  final List<ProxyNode> Function(String, List<ProxyNode>)? filterNodes;
  final Widget Function(String provider, List<ProxyNode> nodes)?
  nodeGridBuilder;

  @override
  ConsumerState<ProviderList> createState() => _ProviderListState();
}

class _ProviderListState extends ConsumerState<ProviderList> {
  final _busy = <String>{};
  final _checking = <String>{};
  final _expanded = <String>{};
  bool _updatingAll = false;

  bool _updatable(Json provider) {
    final vehicle = '${provider['vehicleType'] ?? ''}'.toLowerCase();
    return vehicle != 'compatible' && vehicle != 'inline';
  }

  Future<void> _updateOne(String name) async {
    if (!_busy.add(name)) return;
    setState(() {});
    final api = ref.read(mihomoProvider);
    final source = providersProvider(widget.kind);
    await runAction(context, () async {
      await api.request(['providers', widget.kind, name], method: 'PUT');
      if (mounted && identical(api, ref.read(mihomoProvider))) {
        ref.invalidate(source);
        if (widget.kind == 'proxies') ref.invalidate(proxiesProvider);
        if (widget.kind == 'rules') ref.invalidate(rulesProvider);
      }
    }, successMessage: '已更新 $name');
    if (mounted) setState(() => _busy.remove(name));
  }

  Future<void> _updateAll(List<String> names) async {
    if (_updatingAll || names.isEmpty) return;
    setState(() => _updatingAll = true);
    final api = ref.read(mihomoProvider);
    final source = providersProvider(widget.kind);
    await runAction(context, () async {
      for (final name in names) {
        if (!mounted || !identical(api, ref.read(mihomoProvider))) return;
        setState(() => _busy.add(name));
        try {
          await api.request(['providers', widget.kind, name], method: 'PUT');
        } finally {
          if (mounted) setState(() => _busy.remove(name));
        }
      }
      if (mounted && identical(api, ref.read(mihomoProvider))) {
        ref.invalidate(source);
        if (widget.kind == 'proxies') ref.invalidate(proxiesProvider);
        if (widget.kind == 'rules') ref.invalidate(rulesProvider);
      }
    }, successMessage: '已更新全部 ${names.length} 个提供者');
    if (mounted) setState(() => _updatingAll = false);
  }

  Future<void> _healthcheck(String name) async {
    if (!_checking.add(name)) return;
    setState(() {});
    final api = ref.read(mihomoProvider);
    await runAction(context, () async {
      await api.providerHealthcheck(
        name,
        ref.read(testUrlProvider),
        timeoutMs: ref.read(testTimeoutProvider),
      );
      if (mounted && identical(api, ref.read(mihomoProvider))) {
        ref.invalidate(providersProvider('proxies'));
        ref.invalidate(proxiesProvider);
      }
    }, successMessage: '$name 健康检查完成');
    if (mounted) setState(() => _checking.remove(name));
  }

  @override
  Widget build(BuildContext context) {
    final source = providersProvider(widget.kind);
    final data = ref.watch(source);
    final scheme = prism.Theme.of(context).colorScheme;
    return DataView(
      data,
      retry: () => ref.invalidate(source),
      builder: (data) {
        final providers = (data['providers'] as Json? ?? {}).entries.where((e) {
          final provider = e.value as Json;
          // Mihomo synthesizes Compatible providers for group members;
          // they aren't independent subscriptions and can't be updated.
          if (widget.kind == 'proxies' &&
              '${provider['vehicleType']}'.toLowerCase() == 'compatible') {
            return false;
          }
          if (widget.kind == 'rules') {
            return matches(widget.ruleQuery, [
              e.key,
              provider['behavior'],
              provider['format'],
              provider['vehicleType'],
            ]);
          }
          return proxyMatch(e.key, widget.terms) ||
              objects(
                provider['proxies'],
              ).any((p) => proxyMatch('${p['name']}', widget.terms));
        }).toList();
        final updatableNames = [
          for (final entry in providers)
            if (_updatable(entry.value as Json)) entry.key,
        ];
        if (providers.isEmpty) {
          return PageMessage(
            widget.kind == 'proxies' ? '没有匹配的代理提供者' : '没有匹配的规则提供者',
            glyph: AppGlyphs.resources,
          );
        }
        return CustomScrollView(
          slivers: [
            if (updatableNames.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 12, 8),
                  child: Row(
                    children: [
                      Text(
                        '${providers.length} 个提供者',
                        style: prism.AppTextStyle.footnote
                            .of(context, emphasized: true)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                      const Spacer(),
                      prism.TextButton.icon(
                        onPressed: _updatingAll
                            ? null
                            : () => _updateAll(updatableNames),
                        icon: _updatingAll
                            ? const prism.ActivityIndicator(size: 16)
                            : const prism.GlyphIcon(AppGlyphs.sync, size: 16),
                        label: Text(_updatingAll ? '更新中…' : '更新全部'),
                      ),
                    ],
                  ),
                ),
              ),
            for (final entry in providers) ...[
              ..._buildProviderSlivers(context, entry.key, entry.value as Json),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
          ],
        );
      },
    );
  }

  List<Widget> _buildProviderSlivers(
    BuildContext context,
    String name,
    Json provider,
  ) {
    final scheme = prism.Theme.of(context).colorScheme;
    final vehicle = '${provider['vehicleType'] ?? ''}';
    final behavior = provider['behavior'] as String?;
    final format = provider['format'] as String?;
    final updated = formatRelativeTime(provider['updatedAt']);
    final sub = provider['subscriptionInfo'] as Json?;
    final raw = objects(provider['proxies']);
    final nodes = widget.filterNodes?.call(name, [
      for (final p in raw) (name: '${p['name']}', details: p, provider: name),
    ]);
    final canExpand =
        widget.kind == 'proxies' && nodes != null && nodes.isNotEmpty;
    final autoExpand =
        widget.terms.isNotEmpty && !proxyMatch(name, widget.terms);
    final expanded = canExpand && (_expanded.contains(name) || autoExpand);
    final updatable = _updatable(provider);
    final inset = prism.SurfaceLevel.block.colorOf(scheme);

    Widget? subBar;
    if (sub != null) {
      final upload = number(sub['Upload']);
      final download = number(sub['Download']);
      final total = number(sub['Total']);
      final used = upload + download;
      final expireText = formatExpireDate(sub['Expire']);
      if (total > 0 || used > 0 || expireText.isNotEmpty) {
        final remaining = (total - used).clamp(0, double.infinity);
        subBar = Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              if (total > 0)
                prism.ProportionBar(
                  segments: [
                    (value: upload.round(), color: scheme.secondary),
                    (value: download.round(), color: scheme.primary),
                    (
                      value: remaining.round(),
                      color: prism.SurfaceLevel.inset.colorOf(scheme),
                    ),
                  ],
                ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      total > 0
                          ? '已用 ${dashboardTraffic(used)} / ${dashboardTraffic(total)}'
                          : '已用 ${dashboardTraffic(used)}',
                      style: prism.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                  if (expireText.isNotEmpty)
                    Text(
                      expireText,
                      style: prism.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ],
          ),
        );
      }
    }

    final chips = <Widget>[
      if (vehicle.isNotEmpty)
        prism.TonalChip(
          label: vehicle,
          color: inset,
          foregroundColor: scheme.onSurfaceVariant,
        ),
      if (behavior != null && behavior.isNotEmpty)
        prism.TonalChip(
          label: behavior,
          color: scheme.primaryContainer,
          foregroundColor: scheme.onPrimaryContainer,
        ),
      if (format != null && format.isNotEmpty)
        prism.TonalChip(
          label: format.toUpperCase(),
          color: inset,
          foregroundColor: scheme.onSurfaceVariant,
        ),
      if (provider['ruleCount'] != null)
        prism.TonalChip(
          label: '${provider['ruleCount']} 条规则',
          color: inset,
          foregroundColor: scheme.onSurfaceVariant,
        ),
      if (widget.kind == 'proxies')
        prism.TonalChip(
          label: '${raw.length} 个节点',
          color: inset,
          foregroundColor: scheme.onSurfaceVariant,
        ),
    ];

    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: prism.Card(
            radius: prism.AppCorner.xl,
            fill: prism.SurfaceLevel.card.colorOf(scheme),
            isSelected: expanded,
            inert: !canExpand,
            onPressed: canExpand
                ? () => setState(() {
                    if (!_expanded.remove(name)) _expanded.add(name);
                  })
                : null,
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: inset,
                        shape: prism.AppShape.all(12),
                      ),
                      child: prism.GlyphIcon(
                        widget.kind == 'proxies'
                            ? AppGlyphs.resources
                            : AppGlyphs.rules,
                        size: 18,
                        color: scheme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: prism.AppTextStyle.callout.of(
                              context,
                              emphasized: true,
                            ),
                          ),
                          if (updated.isNotEmpty)
                            Text(
                              '更新于 $updated',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: prism.AppTextStyle.caption1
                                  .of(context)
                                  .copyWith(color: scheme.onSurfaceVariant),
                            ),
                        ],
                      ),
                    ),
                    if (widget.kind == 'proxies')
                      prism.IconButton(
                        tooltip: '健康检查 $name',
                        onPressed: _checking.contains(name)
                            ? null
                            : () => _healthcheck(name),
                        icon: _checking.contains(name)
                            ? const prism.ActivityIndicator(size: 16)
                            : const prism.GlyphIcon(AppGlyphs.speed, size: 18),
                      ),
                    if (updatable)
                      prism.IconButton(
                        tooltip: '更新 $name',
                        onPressed: _busy.contains(name)
                            ? null
                            : () => _updateOne(name),
                        icon: _busy.contains(name)
                            ? const prism.ActivityIndicator(size: 16)
                            : const prism.GlyphIcon(
                                AppGlyphs.refresh,
                                size: 18,
                              ),
                      ),
                    if (canExpand)
                      Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: inset,
                          shape: BoxShape.circle,
                        ),
                        child: AnimatedRotation(
                          turns: expanded ? 0.5 : 0,
                          duration: const Duration(milliseconds: 160),
                          child: prism.GlyphIcon(
                            prism.Glyphs.caretDown,
                            size: 14,
                            fill: 1,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                  ],
                ),
                if (chips.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: chips),
                ],
                ?subBar,
              ],
            ),
          ),
        ),
      ),
      if (expanded && widget.nodeGridBuilder != null)
        widget.nodeGridBuilder!(name, nodes),
    ];
  }
}
