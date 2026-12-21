import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prism_ui/icons/icons.dart' as prism;
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:web/web.dart' as web;

import 'state.dart';
import 'ui/icons/app_glyphs.dart';
import 'ui/prism_localizations.dart';
import 'views/common.dart';
import 'views/controller_switcher.dart';
import 'views/dashboard/dashboard.dart';
import 'views/monitor.dart';
import 'views/proxies.dart';
import 'views/settings.dart';

void main() => runApp(const ProviderScope(retry: _noRetry, child: FlDash()));

// REST errors should be visible immediately. Live WebSockets retry separately.
Duration? _noRetry(int count, Object error) => null;

class FlDash extends StatefulWidget {
  const FlDash({super.key});
  @override
  State<FlDash> createState() => _FlDashState();
}

class _FlDashState extends State<FlDash> {
  late ThemeMode _mode =
      ThemeMode.values
          .where((e) => e.name == readSetting('theme'))
          .firstOrNull ??
      ThemeMode.system;
  late Color _seed = Color(
    int.tryParse(readSetting('seed') ?? '') ?? 0xff007aff,
  );

  ThemeData _theme(Brightness brightness) {
    final scheme = prism.seededColorScheme(
      seedColor: _seed,
      brightness: brightness,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme:
          ColorScheme.fromSeed(
            seedColor: _seed,
            brightness: brightness,
          ).copyWith(
            primary: scheme.primary,
            onPrimary: scheme.onPrimary,
            primaryContainer: scheme.primaryContainer,
            onPrimaryContainer: scheme.onPrimaryContainer,
            surface: scheme.surface,
            surfaceContainerLow: scheme.surfaceContainerLow,
            onSurface: scheme.onSurface,
            onSurfaceVariant: scheme.onSurfaceVariant,
          ),
      fontFamily: 'Roboto',
      scaffoldBackgroundColor: prism.SurfaceLevel.page.colorOf(scheme),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'FlDash',
    localizationsDelegates: const [DashboardLocalizations.delegate],
    debugShowCheckedModeBanner: false,
    themeMode: _mode,
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    builder: (context, child) {
      final prismTheme = prism.ThemeData(
        colorScheme: prism.seededColorScheme(
          seedColor: _seed,
          brightness: Theme.of(context).brightness,
        ),
        fontFamily: 'Roboto',
      );
      final scale = MediaQuery.textScalerOf(context).scale(1);
      return prism.Theme(
        data: prismTheme,
        child: prism.ThemeCrossFade(
          child: prism.MeasureScope(
            measure: prism.Measure.of(context, scale),
            child: prism.BannerHost(
              stacked: false,
              topInset: 54,
              child: child!,
            ),
          ),
        ),
      );
    },
    home: _Shell(
      theme: _mode,
      seed: _seed,
      onTheme: (v) {
        setState(() => _mode = v);
        writeSetting('theme', v.name);
      },
      onSeed: (v) {
        setState(() => _seed = v);
        writeSetting('seed', '${v.toARGB32()}');
      },
    ),
  );
}

const _nav = [
  ('仪表盘', AppGlyphs.dashboard, 'dashboard'),
  ('代理', AppGlyphs.proxies, 'proxies'),
  ('连接', AppGlyphs.connections, 'connections'),
  ('规则', AppGlyphs.rules, 'rules'),
  ('日志', AppGlyphs.logs, 'logs'),
  ('设置', AppGlyphs.settings, 'settings'),
];

int _routeIndexFromHash() {
  final raw = web.window.location.hash.replaceFirst(RegExp(r'^#/?'), '');
  final slug = raw.split('?').first.split('/').first.toLowerCase();
  final index = _nav.indexWhere((item) => item.$3 == slug);
  return index >= 0 ? index : 0;
}

class _Shell extends ConsumerStatefulWidget {
  const _Shell({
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
  ConsumerState<_Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<_Shell> {
  late int _index = _routeIndexFromHash();
  bool _sidebar = true;
  int _searchTrigger = 0;
  StreamSubscription<web.Event>? _hashSub;

  @override
  void initState() {
    super.initState();
    _hashSub = const web.EventStreamProvider<web.Event>('hashchange')
        .forTarget(web.window)
        .listen((_) {
          if (!mounted) return;
          final next = _routeIndexFromHash();
          if (next != _index) setState(() => _index = next);
        });
  }

  @override
  void dispose() {
    unawaited(_hashSub?.cancel());
    super.dispose();
  }

  void _selectPage(int index) {
    if (_index != index) setState(() => _index = index);
    final hash = '#/${_nav[index].$3}';
    if (web.window.location.hash != hash) {
      try {
        web.window.history.replaceState(null, '', hash);
      } catch (_) {
        // Ignore history restrictions in sandboxed frames.
      }
    }
  }

  void _triggerSearch() {
    if (_index >= 1 && _index <= 4) {
      setState(() => _searchTrigger++);
    }
  }

  Future<void> _edit() async {
    final profiles = ref.read(controllersProvider);
    final result = await editController(
      context,
      profiles.entries[profiles.selected],
    );
    if (mounted && result?.entry != null) {
      ref
          .read(controllersProvider.notifier)
          .save(result!.entry!, profiles.selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final version = ref.watch(versionProvider);
    final online = ref.watch(onlineClientProvider);
    final controller = ref.watch(activeControllerProvider);
    final live = ref.watch(
      trafficProvider.select((v) => v.value?.live ?? false),
    );
    final desktop = MediaQuery.sizeOf(context).width >= 700;
    final settings = _index == _nav.length - 1;
    final customHeader = _index >= 1 && _index <= 4 && online != null;
    final status = version.isLoading
        ? '连接中'
        : online == null
        ? '未连接'
        : live
        ? '已连接'
        : '等待实时数据';
    final colors = prism.Theme.of(context).colorScheme;
    Widget header(Widget title, List<Widget> actions) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 12, 4),
      child: Row(
        spacing: desktop ? 6 : 2,
        children: [
          Expanded(child: title),
          ...actions,
          if (!desktop)
            ControllerSwitcher(compact: true, manage: () => _selectPage(5)),
          prism.TextButton.icon(
            onPressed: _edit,
            label: Text(status),
            icon: prism.GlyphIcon(
              live ? AppGlyphs.link : AppGlyphs.block,
              size: 16,
              color: live ? colors.primary : colors.onSurfaceVariant,
            ),
            style: prism.ButtonStyle(
              foregroundColor: WidgetStatePropertyAll(
                live ? colors.primary : colors.onSurfaceVariant,
              ),
            ),
          ),
          if (actions.isEmpty)
            prism.IconButton(
              tooltip: '重试 API 连接',
              onPressed: version.isLoading
                  ? null
                  : () => ref.invalidate(versionProvider),
              icon: const prism.GlyphIcon(AppGlyphs.refresh),
            ),
        ],
      ),
    );
    final Widget page = switch (_index) {
      0 => DashboardPage(
        editController: _edit,
        openGroups: () => _selectPage(1),
        openConnections: () => _selectPage(2),
      ),
      5 => SettingsPage(
        theme: widget.theme,
        seed: widget.seed,
        onTheme: widget.onTheme,
        onSeed: widget.onSeed,
      ),
      _ when online == null => PageMessage(
        version.isLoading
            ? '正在连接 Mihomo…'
            : '${version.error ?? '未连接 Controller'}',
        glyph: version.isLoading ? null : AppGlyphs.link,
        action: version.isLoading
            ? const prism.ActivityIndicator.page()
            : prism.FilledButton(
                onPressed: _edit,
                child: const Text('设置 Controller'),
              ),
      ),
      1 => ProxiesPage(header: header, searchTrigger: _searchTrigger),
      2 => ConnectionsPage(header: header, searchTrigger: _searchTrigger),
      3 => RulesPage(header: header, searchTrigger: _searchTrigger),
      _ => LogsPage(header: header, searchTrigger: _searchTrigger),
    };
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _triggerSearch,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
            _triggerSearch,
      },
      child: Scaffold(
        body: SafeArea(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (desktop)
                Stack(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 64),
                      child: prism.NavigationSidebar(
                        destinations: [
                          for (final (label, glyph, _) in _nav)
                            prism.SidebarDestination(
                              glyph: glyph,
                              label: label,
                            ),
                        ],
                        selectedIndex: _index,
                        expanded: _sidebar,
                        onSelected: _selectPage,
                        onToggle: () => setState(() => _sidebar = !_sidebar),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 64,
                      child: ControllerSwitcher(manage: () => _selectPage(5)),
                    ),
                  ],
                ),
              Expanded(
                child: Column(
                  children: [
                    if (!customHeader)
                      header(
                        Text(
                          _nav[_index].$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: prism.AppTextStyle.title2.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                        const [],
                      ),
                    Expanded(
                      child: KeyedSubtree(
                        key: ObjectKey(controller),
                        child: AnimatedSwitcher(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 220),
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                                opacity: animation,
                                child: ScaleTransition(
                                  scale: Tween(
                                    begin: .985,
                                    end: 1.0,
                                  ).animate(animation),
                                  child: child,
                                ),
                              ),
                          layoutBuilder: (current, previous) => Stack(
                            fit: StackFit.expand,
                            children: [
                              for (final page in previous)
                                IgnorePointer(
                                  child: ExcludeSemantics(child: page),
                                ),
                              ?current,
                            ],
                          ),
                          child: KeyedSubtree(
                            key: ValueKey((
                              _index,
                              settings || _index == 0 ? null : online,
                            )),
                            child: page,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: desktop
            ? null
            : SafeArea(
                top: false,
                child: prism.NavigationBar(
                  destinations: [
                    for (final (index, (label, glyph, _)) in _nav.indexed)
                      prism.NavigationDestination(
                        icon: prism.AnimatedGlyph(
                          glyph: glyph,
                          filled: _index == index,
                        ),
                        label: label,
                      ),
                  ],
                  selectedIndex: _index,
                  onDestinationSelected: _selectPage,
                ),
              ),
      ),
    );
  }
}
