import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prism_ui/icons/icons.dart' as prism;
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:web/web.dart' as web;

import '../api/mihomo.dart';
import '../state.dart';
import '../ui/icons/app_glyphs.dart';
import '../ui/theme_tokens.dart';
import '../ui/theme_widgets.dart';
import 'common.dart';
import 'dns_query.dart';

const _seedPalette = [
  ('天蓝', Color(0xff0288d1)),
  ('海蓝', Color(0xff007aff)),
  ('紫', Color(0xff6750a4)),
  ('绿', Color(0xff36785c)),
  ('青', Color(0xff0d7d8a)),
  ('橙', Color(0xffb55a22)),
  ('粉', Color(0xffa73a72)),
  ('红', Color(0xffb83232)),
];

class SettingsPage extends ConsumerWidget {
  const SettingsPage({
    super.key,
    required this.theme,
    required this.effectiveDark,
    required this.seed,
    required this.background,
    required this.onTheme,
    required this.onSeed,
    required this.onBackground,
  });
  final ThemeMode theme;
  final bool effectiveDark;
  final Color seed;
  final ThemeAsset? background;
  final void Function(ThemeMode mode, BuildContext? originContext) onTheme;
  final ValueChanged<Color> onSeed;
  final ValueChanged<ThemeAsset?> onBackground;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profiles = ref.watch(controllersProvider);
    final manager = ref.read(controllersProvider.notifier);
    final current = profiles.entries[profiles.selected];
    final testUrl = ref.watch(testUrlProvider);
    final online = ref.watch(onlineClientProvider) != null;
    final scheme = prism.Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(0, 4, 0, 32),
          children: [
            const prism.ListHeader(title: '面板版本与更新', atTop: true),
            const _PanelUpdate(),
            const prism.ListHeader(title: 'Controller'),
            PrismCardSection(
              children: [
                for (final (i, entry) in profiles.entries.indexed)
                  prism.Card(
                    fill: Colors.transparent,
                    radius: 0,
                    onPressed: () => manager.select(i),
                    child: prism.ListRow(
                      leading: i == profiles.selected
                          ? const prism.SelectionBadge()
                          : Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  width: 1.5,
                                  color: scheme.outline,
                                ),
                              ),
                            ),
                      title: Text(entry.name),
                      subtitle: Text(entry.address),
                      trailing: prism.IconButton(
                        tooltip: '编辑 ${entry.name}',
                        icon: const prism.GlyphIcon(AppGlyphs.edit, size: 18),
                        onPressed: () async {
                          final edited = await editController(
                            context,
                            entry,
                            removable: profiles.entries.length > 1,
                          );
                          if (!context.mounted || edited == null) return;
                          if (edited.remove) {
                            manager.remove(i);
                          } else if (edited.entry != null) {
                            manager.save(edited.entry!, i);
                          }
                        },
                      ),
                    ),
                  ),
                prism.Card(
                  fill: Colors.transparent,
                  radius: 0,
                  onPressed: () async {
                    final page = Uri.base;
                    final address = page.path.startsWith('/ui/')
                        ? page.origin
                        : '';
                    final added = await editController(
                      context,
                      Controller(name: '', address: address, secret: ''),
                    );
                    if (context.mounted && added?.entry != null) {
                      manager.save(added!.entry!, null);
                    }
                  },
                  child: prism.ListRow(
                    leading: prism.GlyphIcon(
                      AppGlyphs.add,
                      size: 18,
                      color: scheme.primary,
                    ),
                    title: Text(
                      '添加 Controller',
                      style: TextStyle(color: scheme.primary),
                    ),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 4),
              child: Text(
                '当前地址：${current.address} · Secret 保存在此浏览器；远程连接需允许此页面的 Origin，HTTPS 页面仅可连接 HTTPS Controller。',
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            if (online) ...[
              const prism.ListHeader(title: '内核运维与工具'),
              const _CoreTools(),
            ],
            const prism.ListHeader(title: '内核运行配置'),
            if (online)
              const _CoreConfig()
            else
              PrismCardSection(
                children: [
                  prism.ListRow(
                    leading: const prism.GlyphIcon(AppGlyphs.link, size: 18),
                    title: Text(
                      '连接 Controller 后可修改内核运行配置',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            const prism.ListHeader(title: '界面与测速'),
            PrismCardSection(
              children: [
                prism.ListRow(
                  leading: const prism.GlyphIcon(AppGlyphs.settings, size: 18),
                  title: const Text('主题模式'),
                  subtitle: Text(
                    theme == ThemeMode.system
                        ? '跟随系统（当前：${effectiveDark ? '深色' : '浅色'}）'
                        : theme == ThemeMode.dark
                        ? '已手动固定为深色模式'
                        : '已手动固定为浅色模式',
                  ),
                  trailing: Builder(
                    builder: (controlContext) => SizedBox(
                      width: 210,
                      child: prism.SegmentedControl<ThemeMode>(
                        size: prism.TonalButtonSize.compact,
                        stretches: true,
                        value: theme,
                        onChanged: (v) => onTheme(v, controlContext),
                        segments: const [
                          (ThemeMode.system, '系统'),
                          (ThemeMode.light, '浅色'),
                          (ThemeMode.dark, '深色'),
                        ],
                      ),
                    ),
                  ),
                ),
                prism.Card(
                  fill: Colors.transparent,
                  radius: 0,
                  onPressed: () async {
                    final result = await _showBackgroundDialog(
                      context,
                      background,
                    );
                    if (result != null && context.mounted) {
                      onBackground(result.asset);
                    }
                  },
                  child: prism.ListRow(
                    leading: const prism.GlyphIcon(
                      AppGlyphs.dashboard,
                      size: 18,
                    ),
                    title: const Text('页面背景图'),
                    subtitle: Text(
                      background == null || background!.isEmpty
                          ? '未设置（支持单图或浅色/深色双图 URL）'
                          : background!.light == background!.dark
                          ? '${background!.light}'
                          : '浅色 / 深色双主题背景',
                    ),
                    trailing: const prism.GlyphIcon(AppGlyphs.edit, size: 16),
                  ),
                ),
                prism.ListRow(
                  leading: const prism.GlyphIcon(AppGlyphs.search, size: 18),
                  title: const Text('快捷搜索'),
                  subtitle: const Text('在代理、连接、规则或日志页快速打开搜索'),
                  trailing: const Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [ThemeKbd('Ctrl'), ThemeKbd('K')],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 10,
                    children: [
                      Text(
                        '主题配色',
                        style: prism.AppTextStyle.subheadline.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final (label, color) in _seedPalette)
                            prism.Card(
                              shape: prism.AppShape.full,
                              isSelected: seed == color,
                              fillsSelection: true,
                              onPressed: () => onSeed(color),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 6,
                                children: [
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: color,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: seed == color
                                            ? scheme.onPrimary
                                            : scheme.outlineVariant,
                                        width: 1.5,
                                      ),
                                    ),
                                    child: const SizedBox.square(dimension: 14),
                                  ),
                                  Text(
                                    label,
                                    style: prism.AppTextStyle.footnote
                                        .of(context, emphasized: true)
                                        .copyWith(
                                          color: seed == color
                                              ? scheme.onPrimary
                                              : scheme.onSurface,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 10,
                    children: [
                      Text(
                        '测速超时',
                        style: prism.AppTextStyle.subheadline.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final ms in testTimeouts)
                            Semantics(
                              checked: ref.watch(testTimeoutProvider) == ms,
                              child: prism.Chip(
                                label: '${ms ~/ 1000} 秒',
                                selected: ref.watch(testTimeoutProvider) == ms,
                                onPressed: () => ref
                                    .read(testTimeoutProvider.notifier)
                                    .save(ms),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                prism.Card(
                  fill: Colors.transparent,
                  radius: 0,
                  onPressed: () async {
                    final url = await showUrlDialog(context, testUrl);
                    if (url != null && context.mounted) {
                      ref.read(testUrlProvider.notifier).save(url);
                    }
                  },
                  child: prism.ListRow(
                    leading: const prism.GlyphIcon(AppGlyphs.speed, size: 18),
                    title: const Text('延迟测试 URL'),
                    subtitle: Text(testUrl),
                    trailing: const prism.GlyphIcon(AppGlyphs.edit, size: 16),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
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
    final confirmed = await showPrismConfirm(
      context,
      title: '更新 UI？',
      message:
          '将由 ${api.base} 从配置的 external-ui-url 下载并替换面板文件。不会更新 Mihomo 内核，也不会更新独立部署的网站。',
      confirmLabel: '确认更新',
    );
    if (!confirmed || !mounted || api != ref.read(onlineClientProvider)) {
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
      if (local) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('面板更新完成，刷新后载入新版本。'),
            action: SnackBarAction(
              label: '刷新页面',
              onPressed: () => web.window.location.reload(),
            ),
          ),
        );
      } else {
        showFeedback(
          context,
          'Controller 的面板已更新，请访问它的 /ui/ 查看。',
          level: prism.BannerLevel.success,
        );
      }
    } catch (error) {
      if (!mounted) return;
      final unsupported =
          error is MihomoException && [404, 405].contains(error.status);
      showFeedback(
        context,
        unsupported
            ? '此 Controller 不支持更新 UI，可手动解压 dist.zip。'
            : '更新 UI 失败：$error',
        level: prism.BannerLevel.error,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = ref.watch(onlineClientProvider);
    final scheme = prism.Theme.of(context).colorScheme;
    return PrismCardSection(
      children: [
        prism.ListRow(
          leading: const prism.GlyphIcon(AppGlyphs.info, size: 18),
          title: const Text('FlDash 面板版本'),
          trailing: prism.TonalChip(
            label: version,
            color: prism.SurfaceLevel.block.colorOf(scheme),
            foregroundColor: scheme.onSurfaceVariant,
          ),
        ),
        prism.Card(
          fill: Colors.transparent,
          radius: 0,
          inert: api == null || _busy,
          onPressed: api == null || _busy ? null : () => _update(api),
          child: prism.ListRow(
            leading: const prism.GlyphIcon(AppGlyphs.cloudDownload, size: 18),
            title: const Text('更新 UI'),
            subtitle: Text(
              api == null ? '连接 Controller 后可更新面板' : '更新当前 Controller 托管的面板',
            ),
            trailing: _busy
                ? const prism.ActivityIndicator(size: 18)
                : const prism.GlyphIcon(AppGlyphs.chevronForward, size: 16),
          ),
        ),
      ],
    );
  }
}

class _CoreTools extends ConsumerStatefulWidget {
  const _CoreTools();

  @override
  ConsumerState<_CoreTools> createState() => _CoreToolsState();
}

class _CoreToolsState extends ConsumerState<_CoreTools> {
  final _busy = <String>{};

  Future<void> _run(
    String key,
    Future<void> Function(Mihomo api) op, {
    required String success,
    bool invalidateAll = false,
    String? confirmTitle,
    String? confirmMessage,
    String? confirmLabel,
    bool destructive = false,
  }) async {
    if (_busy.contains(key)) return;
    final api = ref.read(onlineClientProvider);
    if (api == null) return;
    if (confirmTitle != null) {
      final ok = await showPrismConfirm(
        context,
        title: confirmTitle,
        message: confirmMessage ?? '',
        confirmLabel: confirmLabel ?? '确认',
        destructive: destructive,
      );
      if (!ok || !mounted || !identical(api, ref.read(onlineClientProvider))) {
        return;
      }
    }
    setState(() => _busy.add(key));
    await runAction(context, () async {
      await op(api);
      if (invalidateAll &&
          mounted &&
          identical(api, ref.read(onlineClientProvider))) {
        ref.invalidate(configProvider);
        ref.invalidate(proxiesProvider);
        ref.invalidate(rulesProvider);
        ref.invalidate(providersProvider('proxies'));
        ref.invalidate(providersProvider('rules'));
      }
    }, successMessage: success);
    if (mounted) setState(() => _busy.remove(key));
  }

  Widget _toolRow({
    required String keyId,
    required prism.Glyph glyph,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool destructive = false,
  }) {
    final scheme = prism.Theme.of(context).colorScheme;
    final busy = _busy.contains(keyId);
    return prism.Card(
      fill: Colors.transparent,
      radius: 0,
      inert: busy,
      onPressed: busy ? null : onTap,
      child: prism.ListRow(
        leading: prism.GlyphIcon(
          glyph,
          size: 18,
          color: destructive ? scheme.error : null,
        ),
        title: Text(
          title,
          style: destructive ? TextStyle(color: scheme.error) : null,
        ),
        subtitle: Text(subtitle),
        trailing: busy
            ? const prism.ActivityIndicator(size: 18)
            : const prism.GlyphIcon(AppGlyphs.chevronForward, size: 16),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(versionProvider).value?.meta == true;
    return PrismCardSection(
      children: [
        _toolRow(
          keyId: 'dns',
          glyph: AppGlyphs.dns,
          title: 'DNS 查询工具',
          subtitle: '使用当前内核 DNS 解析域名并查看记录与 TTL',
          onTap: () => showDnsQuerySheet(context),
        ),
        _toolRow(
          keyId: 'reload',
          glyph: AppGlyphs.refresh,
          title: '重载配置文件',
          subtitle: '重新加载内核当前配置（不重启进程）',
          onTap: () => _run(
            'reload',
            (api) => api.reloadConfig(),
            success: '已重载内核配置',
            invalidateAll: true,
          ),
        ),
        _toolRow(
          keyId: 'fakeip',
          glyph: AppGlyphs.clearAll,
          title: '清空 FakeIP 缓存',
          subtitle: '清除当前 FakeIP 地址池映射',
          onTap: () => _run(
            'fakeip',
            (api) => api.flushFakeIpCache(),
            success: '已清空 FakeIP 缓存',
          ),
        ),
        _toolRow(
          keyId: 'flushDns',
          glyph: AppGlyphs.delete,
          title: '清空 DNS 缓存',
          subtitle: '清除内核内存中的域名解析缓存',
          onTap: () => _run(
            'flushDns',
            (api) => api.flushDnsCache(),
            success: '已清空 DNS 缓存',
          ),
        ),
        _toolRow(
          keyId: 'geo',
          glyph: AppGlyphs.cloudSync,
          title: '更新 Geo 数据库',
          subtitle: '触发内核下载最新的 GeoIP / GeoSite / MMDB 数据',
          onTap: () => _run(
            'geo',
            (api) => api.updateGeo(),
            success: 'Geo 数据库更新完成',
            invalidateAll: true,
          ),
        ),
        _toolRow(
          keyId: 'restart',
          glyph: AppGlyphs.reset,
          title: '重启内核',
          subtitle: '断开当前连接并重新启动 Mihomo 进程',
          destructive: true,
          onTap: () => _run(
            'restart',
            (api) => api.restartCore(),
            success: '已发送重启请求，等待内核恢复连接',
            confirmTitle: '重启内核？',
            confirmMessage: '这会断开所有活跃代理连接，并在内核重新启动期间短暂中断面板连接。',
            confirmLabel: '确认重启',
            destructive: true,
          ),
        ),
        if (meta)
          _toolRow(
            keyId: 'upgrade',
            glyph: AppGlyphs.cloudDownload,
            title: '更新内核',
            subtitle: '触发 Mihomo 在线更新核心二进制文件',
            destructive: true,
            onTap: () => _run(
              'upgrade',
              (api) => api.upgradeCore(),
              success: '内核更新指令已完成',
              confirmTitle: '更新 Mihomo 内核？',
              confirmMessage: '内核会自行下载最新发行版并替换重启，更新期间连接将短暂中断。',
              confirmLabel: '确认更新',
              destructive: true,
            ),
          ),
      ],
    );
  }
}

Future<({Controller? entry, bool remove})?> editController(
  BuildContext context,
  Controller entry, {
  bool removable = false,
}) => prism.showFloatingDialog(
  context: context,
  child: _ControllerDialog(entry, removable),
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
  Widget build(BuildContext context) => prism.AlertDialog(
    title: '连接 Mihomo',
    hasFields: true,
    actions: [
      if (widget.removable)
        prism.TextButton(
          onPressed: () => Navigator.pop(context, (
            entry: null as Controller?,
            remove: true,
          )),
          child: const Text('删除'),
        ),
      prism.TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      prism.TextButton(onPressed: _save, child: const Text('保存并连接')),
    ],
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
              icon: Icon(_showSecret ? Icons.visibility_off : Icons.visibility),
            ),
          ),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: prism.Theme.of(context).colorScheme.error),
          ),
      ],
    ),
  );
}

Future<({ThemeAsset? asset})?> _showBackgroundDialog(
  BuildContext context,
  ThemeAsset? initial,
) => prism.showFloatingDialog<({ThemeAsset? asset})>(
  context: context,
  child: _BackgroundDialog(initial),
);

class _BackgroundDialog extends StatefulWidget {
  const _BackgroundDialog(this.initial);
  final ThemeAsset? initial;
  @override
  State<_BackgroundDialog> createState() => _BackgroundDialogState();
}

class _BackgroundDialogState extends State<_BackgroundDialog> {
  late final _light = TextEditingController(text: widget.initial?.light ?? '');
  late final _dark = TextEditingController(
    text: widget.initial?.dark == widget.initial?.light
        ? ''
        : (widget.initial?.dark ?? ''),
  );
  String? _error;

  @override
  void dispose() {
    _light.dispose();
    _dark.dispose();
    super.dispose();
  }

  bool _validUrl(String v) {
    if (v.isEmpty) return true;
    final uri = Uri.tryParse(v);
    return uri != null &&
        const ['http', 'https', 'data'].contains(uri.scheme) &&
        (uri.scheme == 'data' || uri.host.isNotEmpty);
  }

  void _save() {
    final l = _light.text.trim();
    final d = _dark.text.trim();
    if (!_validUrl(l) || !_validUrl(d)) {
      setState(() => _error = '请输入有效的 HTTP(S) 图片 URL，或留空关闭背景图');
      return;
    }
    if (l.isEmpty && d.isEmpty) {
      Navigator.pop(context, (asset: null));
      return;
    }
    final asset = d.isEmpty
        ? ThemeAsset.single(l)
        : ThemeAsset(light: l.isEmpty ? null : l, dark: d);
    Navigator.pop(context, (asset: asset));
  }

  @override
  Widget build(BuildContext context) => prism.AlertDialog(
    title: '页面背景图',
    hasFields: true,
    actions: [
      if (widget.initial != null && !widget.initial!.isEmpty)
        prism.TextButton(
          onPressed: () => Navigator.pop(context, (asset: null)),
          child: const Text('清除'),
        ),
      prism.TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      prism.TextButton(onPressed: _save, child: const Text('保存')),
    ],
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        TextField(
          controller: _light,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: '通用 / 浅色背景 URL',
            hintText: '仅填此项时浅色与深色共用',
          ),
        ),
        TextField(
          controller: _dark,
          keyboardType: TextInputType.url,
          onSubmitted: (_) => _save(),
          decoration: const InputDecoration(
            labelText: '深色背景 URL（可选）',
            hintText: '留空则复用浅色背景',
          ),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: prism.Theme.of(context).colorScheme.error),
          ),
      ],
    ),
  );
}

Future<String?> showUrlDialog(BuildContext context, String url) =>
    prism.showFloatingDialog<String>(context: context, child: _UrlDialog(url));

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
  Widget build(BuildContext context) => prism.AlertDialog(
    title: '延迟测试 URL',
    hasFields: true,
    actions: [
      prism.TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      prism.TextButton(onPressed: _save, child: const Text('保存')),
    ],
    child: Form(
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
  Widget build(BuildContext context) => prism.AlertDialog(
    title: '${widget.label} 端口',
    hasFields: true,
    actions: [
      prism.TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      prism.TextButton(
        onPressed: port == null ? null : () => Navigator.pop(context, port),
        child: const Text('应用'),
      ),
    ],
    child: TextFormField(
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
  );
}

class _CoreConfig extends ConsumerStatefulWidget {
  const _CoreConfig();
  @override
  ConsumerState<_CoreConfig> createState() => _CoreConfigState();
}

class _CoreConfigState extends ConsumerState<_CoreConfig> {
  bool _pending = false;
  bool _portsExpanded = false;

  Future<void> _patch(Json body) async {
    setState(() => _pending = true);
    final api = ref.read(mihomoProvider);
    await runAction(context, () async {
      await api.patchConfig(body);
      if (mounted) ref.invalidate(configProvider);
    });
    if (mounted) setState(() => _pending = false);
  }

  Widget _popupOption(
    BuildContext context,
    Json data,
    String label,
    String key,
    List<String> options,
  ) {
    final current = '${data[key]}'.toLowerCase();
    final scheme = prism.Theme.of(context).colorScheme;
    return prism.PopupAnchor(
      targetBuilder: (open) => prism.Card(
        fill: Colors.transparent,
        radius: 0,
        inert: _pending,
        onPressed: _pending ? null : open,
        child: prism.ListRow(
          title: Text(label),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              Text(
                current,
                style: prism.AppTextStyle.subheadline
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
              const prism.GlyphIcon(AppGlyphs.chevronDown, size: 14),
            ],
          ),
        ),
      ),
      popupBuilder: (_) => prism.PopupMenu(
        items: [
          for (final value in {...options, current})
            prism.PopupMenuItem(
              label: value,
              checked: value == current,
              onPressed: () {
                if (value != current) _patch({key: value});
              },
            ),
        ],
      ),
    );
  }

  Widget _switchRow(String label, bool enabled, ValueChanged<bool> onChanged) {
    return Semantics(
      toggled: enabled,
      label: label,
      child: prism.Card(
        fill: Colors.transparent,
        radius: 0,
        inert: _pending,
        onPressed: _pending ? null : () => onChanged(!enabled),
        child: prism.ListRow(
          title: Text(label),
          trailing: ExcludeSemantics(
            child: prism.Switch(
              value: enabled,
              onChanged: _pending ? null : onChanged,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = prism.Theme.of(context).colorScheme;
    return DataView(
      ref.watch(configProvider),
      retry: () => ref.invalidate(configProvider),
      builder: (data) {
        final mode = data['mode'] is String
            ? '${data['mode']}'.toLowerCase()
            : null;
        final tun = data['tun'];
        final tunEnabled = tun is Json && tun['enable'] is bool
            ? tun['enable'] as bool
            : null;
        final portFields = [
          for (final (key, label) in const [
            ('mixed-port', 'Mixed'),
            ('port', 'HTTP'),
            ('socks-port', 'SOCKS'),
            ('redir-port', 'Redir'),
            ('tproxy-port', 'TProxy'),
          ])
            if (data[key] case final int port) (key, label, port),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PrismCardSection(
              children: [
                if (mode != null &&
                    const ['rule', 'global', 'direct'].contains(mode))
                  prism.ListRow(
                    title: const Text('运行模式'),
                    trailing: SizedBox(
                      width: 210,
                      child: prism.SegmentedControl<String>(
                        size: prism.TonalButtonSize.compact,
                        stretches: true,
                        value: mode,
                        onChanged: (v) {
                          if (!_pending && v != mode) _patch({'mode': v});
                        },
                        segments: const [
                          ('rule', '规则'),
                          ('global', '全局'),
                          ('direct', '直连'),
                        ],
                      ),
                    ),
                  )
                else if (mode != null)
                  _popupOption(context, data, '运行模式', 'mode', const [
                    'rule',
                    'global',
                    'direct',
                  ]),
                if (data['log-level'] is String)
                  _popupOption(context, data, '日志等级', 'log-level', const [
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
                    _switchRow(label, enabled, (v) => _patch({key: v})),
                if (tunEnabled != null)
                  _switchRow(
                    'TUN 模式',
                    tunEnabled,
                    (v) => _patch({
                      'tun': {'enable': v},
                    }),
                  ),
                if (data['find-process-mode'] is String)
                  _popupOption(
                    context,
                    data,
                    '进程匹配',
                    'find-process-mode',
                    const ['off', 'strict', 'always'],
                  ),
                if (portFields.isNotEmpty) ...[
                  prism.Card(
                    fill: Colors.transparent,
                    radius: 0,
                    onPressed: () =>
                        setState(() => _portsExpanded = !_portsExpanded),
                    child: prism.ListRow(
                      title: const Text('代理监听端口'),
                      subtitle: const Text('0 表示关闭，不影响 Controller 地址'),
                      trailing: AnimatedRotation(
                        turns: _portsExpanded ? 0.5 : 0,
                        duration: const Duration(milliseconds: 160),
                        child: const prism.GlyphIcon(
                          AppGlyphs.chevronDown,
                          size: 16,
                        ),
                      ),
                    ),
                  ),
                  if (_portsExpanded)
                    for (final (key, label, port) in portFields)
                      prism.Card(
                        fill: prism.SurfaceLevel.block.colorOf(scheme),
                        radius: 0,
                        inert: _pending,
                        onPressed: _pending
                            ? null
                            : () async {
                                final result = await prism
                                    .showFloatingDialog<int>(
                                      context: context,
                                      child: _PortDialog(label, port),
                                    );
                                if (mounted &&
                                    result != null &&
                                    result != port) {
                                  await _patch({key: result});
                                }
                              },
                        child: prism.ListRow(
                          padding: const EdgeInsets.fromLTRB(32, 0, 16, 0),
                          title: Text('$label 端口'),
                          trailing: Text(
                            '$port',
                            style: prism.AppTextStyle.subheadline
                                .of(context)
                                .toTabular
                                .copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ),
                ],
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 4),
              child: Text(
                '修改作用于当前内核运行状态，不会编辑本地配置文件。',
                style: prism.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        );
      },
    );
  }
}
