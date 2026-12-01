import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/mihomo.dart';
import '../state.dart';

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
  const ProviderList({super.key, required this.kind});
  final String kind;
  @override
  ConsumerState<ProviderList> createState() => _ProviderListState();
}

class _ProviderListState extends ConsumerState<ProviderList> {
  final _busy = <String>{};
  String _query = '';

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
          return matches(_query, [e.key, provider['behavior']]);
        }).toList();
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: SearchBox(
                (q) => setState(() => _query = q),
                hint: widget.kind == 'proxies' ? '搜索代理提供者' : '搜索 Provider',
              ),
            ),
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
                        final nodes = objects(provider['proxies']);
                        if (nodes.isEmpty) {
                          return ListTile(
                            title: Text(name),
                            subtitle: subtitle,
                            trailing: button,
                          );
                        }
                        return ExpansionTile(
                          title: Text(name),
                          subtitle: subtitle,
                          leading: button,
                          children: [
                            for (final node in nodes)
                              ListTile(
                                dense: true,
                                title: Text('${node['name']}'),
                                subtitle: Text('${node['type']}'),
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
