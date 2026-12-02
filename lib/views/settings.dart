import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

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
        _section(context, '面板版本与更新'),
        const _PanelUpdate(),
        const Divider(),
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
          title: const Text('测速超时'),
          subtitle: Wrap(
            spacing: 8,
            children: [
              for (final ms in testTimeouts)
                ChoiceChip(
                  label: Text('${ms ~/ 1000} 秒'),
                  selected: ref.watch(testTimeoutProvider) == ms,
                  onSelected: (_) =>
                      ref.read(testTimeoutProvider.notifier).save(ms),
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

class _PanelUpdate extends ConsumerStatefulWidget {
  const _PanelUpdate();

  @override
  ConsumerState<_PanelUpdate> createState() => _PanelUpdateState();
}

class _PanelUpdateState extends ConsumerState<_PanelUpdate> {
  static const version = String.fromEnvironment(
    'FLUTTER_BUILD_NAME',
    defaultValue: '开发版',
  );
  bool _busy = false;

  Future<void> _update(Mihomo api) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('更新 UI？'),
        content: Text(
          '将由 ${api.base} 从配置的 external-ui-url 下载并替换面板文件。不会更新 Mihomo 内核，也不会更新独立部署的网站。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认更新'),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !mounted ||
        api != ref.read(onlineClientProvider)) {
      return;
    }
    setState(() => _busy = true);
    try {
      await api.updateUi();
      if (!mounted) return;
      final page = Uri.base;
      final local =
          page.origin == api.base.origin &&
          page.path.startsWith(api.endpoint(['ui', '']).path);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            local ? '面板更新完成，刷新后载入新版本。' : 'Controller 的面板已更新，请访问它的 /ui/ 查看。',
          ),
          action: local
              ? SnackBarAction(
                  label: '刷新页面',
                  onPressed: () => web.window.location.reload(),
                )
              : null,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      final unsupported =
          error is MihomoException && [404, 405].contains(error.status);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            unsupported
                ? '此 Controller 不支持更新 UI，可手动解压 dist.zip。'
                : '更新 UI 失败：$error',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = ref.watch(onlineClientProvider);
    return Column(
      children: [
        const ListTile(title: Text('FlDash 面板版本'), trailing: Text(version)),
        ListTile(
          title: const Text('更新 UI'),
          subtitle: Text(
            api == null ? '连接 Controller 后可更新面板' : '更新当前 Controller 托管的面板',
          ),
          trailing: _busy
              ? const SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.system_update_alt),
          enabled: api != null && !_busy,
          onTap: api == null || _busy ? null : () => _update(api),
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

class _PortDialog extends StatefulWidget {
  const _PortDialog(this.label, this.port);
  final String label;
  final int port;
  @override
  State<_PortDialog> createState() => _PortDialogState();
}

class _PortDialogState extends State<_PortDialog> {
  late int? port = widget.port;
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('${widget.label} 端口'),
    content: TextFormField(
      initialValue: widget.port.toString(),
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: '监听端口',
        helperText: '0 表示关闭此监听器',
        errorText: port == null ? '请输入 0–65535 的整数' : null,
      ),
      onChanged: (v) => setState(() {
        final n = int.tryParse(v.trim());
        port = n != null && n >= 0 && n <= 65535 ? n : null;
      }),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: port == null ? null : () => Navigator.pop(context, port),
        child: const Text('应用'),
      ),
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
          ('tcp-concurrent', 'TCP 并发连接'),
          ('sniffing', '协议嗅探'),
        ])
          if (data[key] case final bool enabled)
            SwitchListTile(
              title: Text(label),
              value: enabled,
              onChanged: _pending ? null : (v) => _update(key, v),
            ),
        if (data['find-process-mode'] is String)
          _option(data, '进程匹配', 'find-process-mode', const [
            'off',
            'strict',
            'always',
          ]),
        ExpansionTile(
          title: const Text('代理监听端口'),
          subtitle: const Text('0 表示关闭，不影响 Controller 地址'),
          children: [
            for (final (key, label) in const [
              ('mixed-port', 'Mixed'),
              ('port', 'HTTP'),
              ('socks-port', 'SOCKS'),
              ('redir-port', 'Redir'),
              ('tproxy-port', 'TProxy'),
            ])
              if (data[key] case final int port)
                ListTile(
                  title: Text('$label 端口'),
                  trailing: Text('$port'),
                  enabled: !_pending,
                  onTap: () async {
                    final result = await showDialog<int>(
                      context: context,
                      builder: (_) => _PortDialog(label, port),
                    );
                    if (mounted && result != null && result != port) {
                      await _update(key, result);
                    }
                  },
                ),
          ],
        ),
        const ListTile(
          dense: true,
          subtitle: Text('修改作用于当前内核运行状态，不会编辑本地配置文件。'),
        ),
      ],
    ),
  );
}
