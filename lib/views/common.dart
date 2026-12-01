import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/mihomo.dart';
import '../state.dart';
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
    loading: () => const Center(child: CircularProgressIndicator()),
    error: (error, _) => PageMessage(
      '$error',
      action: OutlinedButton(onPressed: retry, child: const Text('重试')),
    ),
  );
}

class PageMessage extends StatelessWidget {
  const PageMessage(this.text, {super.key, this.action});
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          Text(text, textAlign: TextAlign.center),
          ?action,
        ],
      ),
    ),
  );
}

class SearchBox extends StatelessWidget {
  const SearchBox(this.onChanged, {super.key, required this.hint});
  final ValueChanged<String> onChanged;
  final String hint;
  @override
  Widget build(BuildContext context) => TextField(
    onChanged: (value) => onChanged(value.trim().toLowerCase()),
    decoration: InputDecoration(
      hintText: hint,
      prefixIcon: const Icon(Icons.search),
      isDense: true,
    ),
  );
}

bool matches(String query, Iterable<Object?> values) =>
    query.isEmpty ||
    values.any(
      (value) =>
          value != null && value.toString().toLowerCase().contains(query),
    );

Future<void> runAction(
  BuildContext context,
  Future<void> Function() operation,
) async {
  try {
    await operation();
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }
}

class ProviderList extends ConsumerStatefulWidget {
  const ProviderList({
    super.key,
    required this.kind,
    this.terms = const [],
    this.ruleQuery = '',
    this.filterNodes,
  });
  final String kind, ruleQuery;
  final List<String> terms;
  final List<ProxyNode> Function(String, List<ProxyNode>)? filterNodes;
  @override
  ConsumerState<ProviderList> createState() => _ProviderListState();
}

class _ProviderListState extends ConsumerState<ProviderList> {
  final _busy = <String>{};

  @override
  Widget build(BuildContext context) {
    final source = providersProvider(widget.kind);
    final data = ref.watch(source);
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
          if (widget.kind == 'rules') return matches(widget.ruleQuery, [e.key]);
          return proxyMatch(e.key, widget.terms) ||
              objects(
                provider['proxies'],
              ).any((p) => proxyMatch('${p['name']}', widget.terms));
        }).toList();
        return Column(
          children: [
            Expanded(
              child: providers.isEmpty
                  ? PageMessage(
                      widget.kind == 'proxies'
                          ? '没有匹配的代理提供者'
                          : '没有匹配的 Provider',
                    )
                  : ListView.builder(
                      itemCount: providers.length,
                      itemBuilder: (context, index) {
                        final entry = providers[index];
                        final name = entry.key;
                        final provider = entry.value as Json;
                        final vehicle = '${provider['vehicleType'] ?? ''}';
                        final details = [
                          vehicle,
                          provider['behavior'],
                          if (provider['ruleCount'] != null)
                            '${provider['ruleCount']} 条规则',
                          if (provider['proxies'] case List nodes)
                            '${nodes.length} 个节点',
                          provider['updatedAt'],
                        ].where((e) => e != null && e != '').join(' · ');
                        final button =
                            vehicle.toLowerCase() == 'compatible' ||
                                vehicle.toLowerCase() == 'inline'
                            ? null
                            : IconButton(
                                tooltip: '更新 $name',
                                icon: _busy.contains(name)
                                    ? const SizedBox.square(
                                        dimension: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.refresh),
                                onPressed: _busy.contains(name)
                                    ? null
                                    : () async {
                                        setState(() => _busy.add(name));
                                        await runAction(context, () async {
                                          final api = ref.read(mihomoProvider);
                                          await api.request([
                                            'providers',
                                            widget.kind,
                                            name,
                                          ], method: 'PUT');
                                          if (mounted &&
                                              identical(
                                                api,
                                                ref.read(mihomoProvider),
                                              )) {
                                            ref.invalidate(source);
                                            if (widget.kind == 'proxies') {
                                              ref.invalidate(proxiesProvider);
                                            }
                                            if (widget.kind == 'rules') {
                                              ref.invalidate(rulesProvider);
                                            }
                                          }
                                        });
                                        if (mounted) {
                                          setState(() => _busy.remove(name));
                                        }
                                      },
                              );
                        final subtitle = Text(details);
                        final raw = objects(provider['proxies']);
                        final nodes = widget.filterNodes?.call(name, [
                          for (final p in raw)
                            (name: '${p['name']}', details: p, provider: name),
                        ]);
                        if (nodes == null || nodes.isEmpty) {
                          return ListTile(
                            title: Text(name),
                            subtitle: subtitle,
                            trailing: button,
                          );
                        }
                        return ExpansionTile(
                          key: ValueKey((name, widget.terms.join(' '))),
                          initiallyExpanded: !proxyMatch(name, widget.terms),
                          title: Text(name),
                          subtitle: subtitle,
                          leading: button,
                          children: [
                            for (final node in nodes)
                              ListTile(
                                dense: true,
                                title: Text(node.name),
                                subtitle: Text('${node.details['type']}'),
                              ),
                          ],
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}
