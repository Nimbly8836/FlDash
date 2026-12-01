import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/mihomo.dart';
import '../state.dart';
import 'common.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({
    super.key,
    required this.theme,
    required this.seed,
    required this.onTheme,
    required this.onSeed,
  });
  final ThemeMode theme;
  final Color seed;
  final ValueChanged<ThemeMode> onTheme;
  final ValueChanged<Color> onSeed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profiles = ref.watch(controllersProvider);
    final manager = ref.read(controllersProvider.notifier);
    final current = profiles.entries[profiles.selected];
    final testUrl = ref.watch(testUrlProvider);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        _section(context, 'Controller'),
        profiles.entries.indexed
            .map(
              (e) => RadioListTile<int>(
                value: e.$1,
                title: Text(e.$2.name),
                subtitle: Text(e.$2.address),
                secondary: IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  tooltip: '编辑 ${e.$2.name}',
                  onPressed: () async {
                    final edited = await editController(
                      context,
                      e.$2,
                      removable: profiles.entries.length > 1,
                    );
                    if (!context.mounted || edited == null) return;
                    if (edited.remove) {
                      manager.remove(e.$1);
                    } else if (edited.entry != null) {
                      manager.save(edited.entry!, e.$1);
                    }
                  },
                ),
              ),
            )
            .letRadioGroup(profiles.selected, (v) => manager.select(v!)),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('添加 Controller'),
            onPressed: () async {
              final page = Uri.base;
              final address = page.path.startsWith('/ui/') ? page.origin : '';
              final added = await editController(
                context,
                Controller(name: '', address: address, secret: ''),
              );
              if (context.mounted && added?.entry != null) {
                manager.save(added!.entry!, null);
              }
            },
          ),
        ),
        ListTile(
          dense: true,
          title: Text('当前地址：${current.address}'),
          subtitle: const Text(
            'Secret 保存在此浏览器。远程连接需允许此页面的 Origin；HTTPS 页面仅可连接 HTTPS Controller。',
          ),
        ),
        const Divider(),
        _section(context, '内核运行配置'),
        if (ref.watch(onlineClientProvider) != null)
          const _CoreConfig()
        else
          const ListTile(title: Text('连接 Controller 后可修改配置')),
        const Divider(),
        _section(context, '界面与测速'),
        ListTile(
          title: const Text('主题'),
          trailing: DropdownButton<ThemeMode>(
            value: theme,
            items: const [
              DropdownMenuItem(value: ThemeMode.system, child: Text('跟随系统')),
              DropdownMenuItem(value: ThemeMode.light, child: Text('浅色')),
              DropdownMenuItem(value: ThemeMode.dark, child: Text('深色')),
            ],
            onChanged: (v) => onTheme(v!),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (label, color) in const [
                ('蓝', Color(0xff007aff)),
                ('紫', Color(0xff6750a4)),
                ('绿', Color(0xff36785c)),
                ('橙', Color(0xffb55a22)),
                ('粉', Color(0xffa73a72)),
              ])
                ChoiceChip(
                  label: Text(label),
                  avatar: Icon(Icons.circle, size: 16, color: color),
                  selected: seed == color,
                  onSelected: (_) => onSeed(color),
                ),
            ],
          ),
        ),
        ListTile(
          title: const Text('延迟测试 URL'),
          subtitle: Text(testUrl),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () async {
            final url = await showDialog<String>(
              context: context,
              builder: (_) => _UrlDialog(testUrl),
            );
            if (url != null && context.mounted) {
              ref.read(testUrlProvider.notifier).save(url);
            }
          },
        ),
      ],
    );
  }
}

extension on Iterable<Widget> {
  RadioGroup<int> letRadioGroup(int selected, ValueChanged<int?> onChanged) =>
      RadioGroup<int>(
        groupValue: selected,
        onChanged: onChanged,
        child: Column(children: toList()),
      );
}

Widget _section(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
  child: Text(text, style: Theme.of(context).textTheme.titleMedium),
);

Future<({Controller? entry, bool remove})?> editController(
  BuildContext context,
  Controller entry, {
  bool removable = false,
}) => showDialog(
  context: context,
  builder: (_) => _ControllerDialog(entry, removable),
);

class _ControllerDialog extends StatefulWidget {
  const _ControllerDialog(this.entry, this.removable);
  final Controller entry;
  final bool removable;
  @override
  State<_ControllerDialog> createState() => _ControllerDialogState();
}

class _ControllerDialogState extends State<_ControllerDialog> {
  late final _name = TextEditingController(text: widget.entry.name);
  late final _address = TextEditingController(text: widget.entry.address);
  late final _secret = TextEditingController(text: widget.entry.secret);
  String? _error;
  bool _showSecret = false;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _secret.dispose();
    super.dispose();
  }

  void _save() {
    try {
      final uri = controllerUri(_address.text, Uri.base);
      final name = _name.text.trim();
      Navigator.pop(context, (
        entry: Controller(
          name: name.isEmpty ? uri.host : name,
          address: uri.toString(),
          secret: _secret.text,
        ),
        remove: false,
      ));
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('连接 Mihomo'),
    scrollable: true,
    content: SizedBox(
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: '名称'),
          ),
          TextField(
            controller: _address,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Controller 地址',
              hintText: 'http://192.168.1.1:9090',
            ),
          ),
          TextField(
            controller: _secret,
            obscureText: !_showSecret,
            autocorrect: false,
            enableSuggestions: false,
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              labelText: 'Secret',
              suffixIcon: IconButton(
                tooltip: _showSecret ? '隐藏 Secret' : '显示 Secret',
                onPressed: () => setState(() => _showSecret = !_showSecret),
                icon: Icon(
                  _showSecret ? Icons.visibility_off : Icons.visibility,
                ),
              ),
            ),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      if (widget.removable)
        TextButton(
          onPressed: () => Navigator.pop(context, (
            entry: null as Controller?,
            remove: true,
          )),
          child: const Text('删除'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _save, child: const Text('保存并连接')),
    ],
  );
}

class _UrlDialog extends StatefulWidget {
  const _UrlDialog(this.url);
  final String url;
  @override
  State<_UrlDialog> createState() => _UrlDialogState();
}

class _UrlDialogState extends State<_UrlDialog> {
  final _form = GlobalKey<FormState>();
  late String _value = widget.url;
  void _save() {
    if (_form.currentState!.validate()) Navigator.pop(context, _value.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('延迟测试 URL'),
    content: Form(
      key: _form,
      child: TextFormField(
        initialValue: widget.url,
        keyboardType: TextInputType.url,
        onChanged: (v) => _value = v,
        onFieldSubmitted: (_) => _save(),
        validator: (v) {
          final uri = Uri.tryParse(v?.trim() ?? '');
          return uri != null &&
                  const ['http', 'https'].contains(uri.scheme) &&
                  uri.host.isNotEmpty
              ? null
              : '请输入有效的 HTTP(S) URL';
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _save, child: const Text('保存')),
    ],
  );
}

class _CoreConfig extends ConsumerStatefulWidget {
  const _CoreConfig();
  @override
  ConsumerState<_CoreConfig> createState() => _CoreConfigState();
}

class _CoreConfigState extends ConsumerState<_CoreConfig> {
  bool _pending = false;
  Future<void> _update(String key, Object value) async {
    setState(() => _pending = true);
    final api = ref.read(mihomoProvider);
    await runAction(context, () async {
      await api.request(['configs'], method: 'PATCH', body: {key: value});
      if (mounted) ref.invalidate(configProvider);
    });
    if (mounted) setState(() => _pending = false);
  }

  Widget _option(Json data, String label, String key, List<String> options) {
    final current = '${data[key]}'.toLowerCase();
    return ListTile(
      title: Text(label),
      trailing: DropdownButton<String>(
        value: current,
        items: [
          for (final value in {...options, current})
            DropdownMenuItem(value: value, child: Text(value)),
        ],
        onChanged: _pending ? null : (v) => _update(key, v!),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => DataView(
    ref.watch(configProvider),
    retry: () => ref.invalidate(configProvider),
    builder: (data) => Column(
      children: [
        if (data['mode'] is String)
          _option(data, '运行模式', 'mode', const ['rule', 'global', 'direct']),
        if (data['log-level'] is String)
          _option(data, '日志等级', 'log-level', const [
            'silent',
            'error',
            'warning',
            'info',
            'debug',
          ]),
        for (final (key, label) in const [
          ('allow-lan', 'Allow LAN'),
          ('ipv6', 'IPv6'),
        ])
          if (data[key] case final bool enabled)
            SwitchListTile(
              title: Text(label),
              value: enabled,
              onChanged: _pending ? null : (v) => _update(key, v),
            ),
        const ListTile(
          dense: true,
          subtitle: Text('修改作用于当前内核运行状态，不会编辑本地配置文件。'),
        ),
      ],
    ),
  );
}
