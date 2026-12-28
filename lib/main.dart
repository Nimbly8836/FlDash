import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prism_ui/icons/icons.dart' as prism;
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:web/web.dart' as web;

import 'state.dart';
import 'ui/icons/app_glyphs.dart';
import 'ui/prism_localizations.dart';
import 'ui/theme_blinds_transition.dart';
import 'ui/theme_tokens.dart';
import 'ui/theme_web.dart';
import 'ui/theme_widgets.dart';
import 'views/common.dart';
import 'views/controller_switcher.dart';
import 'views/dashboard/dashboard.dart';
import 'views/monitor.dart';
import 'views/proxies.dart';
import 'views/settings.dart';

void main() => runApp(const ProviderScope(retry: _noRetry, child: FlDash()));

// REST errors should be visible immediately. Live WebSockets retry separately.
Duration? _noRetry(int count, Object error) => null;

ThemeAsset? _readStoredBackground() {
  final raw = readSetting('background');
  if (raw == null || raw.isEmpty) return null;
  try {
    return ThemeAsset.fromJson(jsonDecode(raw));
  } on FormatException {
    return ThemeAsset.fromJson(raw);
  }
}

class FlDash extends StatefulWidget {
  const FlDash({super.key});
  @override
  State<FlDash> createState() => _FlDashState();
}

class _FlDashState extends State<FlDash> {
  final _blindsKey = GlobalKey<ThemeBlindsTransitionState>();
  final ExternalThemeConfig _external = readExternalThemeConfig();
  late ThemeMode _mode =
      ThemeMode.values
          .where((e) => e.name == readSetting('theme'))
          .firstOrNull ??
      ThemeMode.system;
  late Color _seed = Color(
    int.tryParse(readSetting('seed') ?? '') ?? defaultLightPrimary.toARGB32(),
  );
  late ThemeAsset? _background = _readStoredBackground();
  late bool _systemDark = readSystemDarkMode();
  StreamSubscription<bool>? _mediaSub;

  Brightness get _effectiveBrightness => switch (_mode) {
    ThemeMode.dark => Brightness.dark,
    ThemeMode.light => Brightness.light,
    ThemeMode.system => _systemDark ? Brightness.dark : Brightness.light,
  };

  ThemeAsset? get _activeBackground => _background ?? _external.background;

  AppThemeTokens _tokens(Brightness brightness) => AppThemeTokens.resolve(
    brightness: brightness,
    seedColor: _seed,
    external: _external,
  );

  void _syncDom() {
    final brightness = _effectiveBrightness;
    syncDocumentTheme(
      _tokens(brightness),
      backgroundUrl: _activeBackground?.resolve(brightness),
    );
  }

  void _applyThemeMode(ThemeMode next, {BuildContext? originContext}) {
    final nextDark = switch (next) {
      ThemeMode.dark => true,
      ThemeMode.light => false,
      ThemeMode.system => _systemDark,
    };
    final brightnessChanged =
        nextDark != (_effectiveBrightness == Brightness.dark);
    void commit() {
      if (!mounted) return;
      setState(() => _mode = next);
      writeSetting('theme', next.name);
      _syncDom();
    }

    final blinds = _blindsKey.currentState;
    if (blinds == null || !brightnessChanged) {
      commit();
      return;
    }
    unawaited(
      blinds.toggleTheme(originContext: originContext, onApply: commit),
    );
  }

  @override
  void initState() {
    super.initState();
    _syncDom();
    _mediaSub = watchSystemDarkMode().listen((dark) {
      if (!mounted || dark == _systemDark) return;
      setState(() => _systemDark = dark);
      _syncDom();
    });
  }

  @override
  void dispose() {
    unawaited(_mediaSub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lightTokens = _tokens(Brightness.light);
    final darkTokens = _tokens(Brightness.dark);
    final effectiveBrightness = _effectiveBrightness;
    final activeTokens = effectiveBrightness == Brightness.dark
        ? darkTokens
        : lightTokens;
    return MaterialApp(
      title: 'FlDash',
      localizationsDelegates: const [DashboardLocalizations.delegate],
      debugShowCheckedModeBanner: false,
      themeMode: _mode,
      themeAnimationDuration: Duration.zero,
      theme: lightTokens.toMaterialTheme(),
      darkTheme: darkTokens.toMaterialTheme(),
      builder: (context, child) {
        final brightness = _mode == ThemeMode.system
            ? Theme.of(context).brightness
            : effectiveBrightness;
        final tokens = brightness == Brightness.dark ? darkTokens : lightTokens;
        final prismTheme = prism.ThemeData(
          colorScheme: tokens.toPrismColorScheme(),
          fontFamily: 'Roboto',
        );
        final scale = MediaQuery.textScalerOf(context).scale(1);
        return prism.Theme(
          data: prismTheme,
          child: ThemeBlindsTransition(
            key: _blindsKey,
            prefersReducedMotion: readPrefersReducedMotion,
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
        effectiveDark: activeTokens.isDark,
        seed: _seed,
        logoAsset: _external.logo,
        backgroundAsset: _activeBackground,
        userBackground: _background,
        onTheme: (v, origin) => _applyThemeMode(v, originContext: origin),
        onSeed: (v) {
          setState(() => _seed = v);
          writeSetting('seed', '${v.toARGB32()}');
          _syncDom();
        },
        onBackground: (v) {
          setState(() => _background = v);
          writeSetting('background', v == null ? '' : jsonEncode(v.toJson()));
          _syncDom();
        },
      ),
    );
  }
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
    required this.effectiveDark,
    required this.seed,
    required this.logoAsset,
    required this.backgroundAsset,
    required this.userBackground,
    required this.onTheme,
    required this.onSeed,
    required this.onBackground,
  });
  final ThemeMode theme;
  final bool effectiveDark;
  final Color seed;
  final ThemeAsset? logoAsset;
  final ThemeAsset? backgroundAsset;
  final ThemeAsset? userBackground;
  final void Function(ThemeMode mode, BuildContext? originContext) onTheme;
  final ValueChanged<Color> onSeed;
  final ValueChanged<ThemeAsset?> onBackground;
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
    final status = version.isLoading
        ? '连接中'
        : online == null
        ? '未连接'
        : live
        ? '已连接'
        : '等待实时数据';
    final colors = prism.Theme.of(context).colorScheme;
    final hasBg =
        widget.backgroundAsset?.resolve(
          widget.effectiveDark ? Brightness.dark : Brightness.light,
        ) !=
        null;
    final themeTooltip = widget.effectiveDark ? '切换浅色模式' : '切换深色模式';
    Widget header(Widget title, List<Widget> actions) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 12, 4),
      child: Row(
        spacing: desktop ? 6 : 2,
        children: [
          Expanded(child: title),
          ...actions,
          Builder(
            builder: (buttonContext) => prism.IconButton(
              tooltip: themeTooltip,
              onPressed: () => widget.onTheme(
                widget.effectiveDark ? ThemeMode.light : ThemeMode.dark,
                buttonContext,
              ),
              icon: Icon(
                widget.effectiveDark
                    ? Icons.light_mode_rounded
                    : Icons.dark_mode_rounded,
                size: 19,
              ),
            ),
          ),
          if (!desktop)
            ControllerSwitcher(
              compact: true,
              logoAsset: widget.logoAsset,
              manage: () => _selectPage(5),
            ),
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
    Widget withDefaultHeader(Widget child) => Column(
      children: [
        header(
          Text(
            _nav[_index].$1,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: prism.AppTextStyle.title2.of(context, emphasized: true),
          ),
          const [],
        ),
        Expanded(child: child),
      ],
    );
    final Widget page = switch (_index) {
      0 => withDefaultHeader(
        DashboardPage(
          editController: _edit,
          openGroups: () => _selectPage(1),
          openConnections: () => _selectPage(2),
        ),
      ),
      5 => withDefaultHeader(
        SettingsPage(
          theme: widget.theme,
          effectiveDark: widget.effectiveDark,
          seed: widget.seed,
          background: widget.userBackground,
          onTheme: widget.onTheme,
          onSeed: widget.onSeed,
          onBackground: widget.onBackground,
        ),
      ),
      _ when online == null => withDefaultHeader(
        PageMessage(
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
      child: ThemeBackgroundLayer(
        asset: widget.backgroundAsset,
        child: Scaffold(
          backgroundColor: hasBg ? Colors.transparent : null,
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
                        child: ControllerSwitcher(
                          logoAsset: widget.logoAsset,
                          manage: () => _selectPage(5),
                        ),
                      ),
                    ],
                  ),
                Expanded(
                  child: KeyedSubtree(
                    key: ObjectKey(controller),
                    child: prism.PageTransitionSwitcher(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 340),
                      layoutBuilder: (entries) =>
                          Stack(fit: StackFit.expand, children: entries),
                      transitionBuilder:
                          (child, primaryAnimation, secondaryAnimation) =>
                              _PageFadeThrough(
                                primaryAnimation: primaryAnimation,
                                secondaryAnimation: secondaryAnimation,
                                child: RepaintBoundary(child: child),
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
      ),
    );
  }
}

class _PageFadeThrough extends StatelessWidget {
  const _PageFadeThrough({
    required this.primaryAnimation,
    required this.secondaryAnimation,
    required this.child,
  });

  final Animation<double> primaryAnimation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  static final _fadeIn = TweenSequence<double>([
    TweenSequenceItem(tween: ConstantTween(0.0), weight: 26),
    TweenSequenceItem(
      tween: Tween(
        begin: 0.0,
        end: 1.0,
      ).chain(CurveTween(curve: const Cubic(0.0, 0.0, 0.2, 1.0))),
      weight: 74,
    ),
  ]);

  static final _scaleIn = TweenSequence<double>([
    TweenSequenceItem(tween: ConstantTween(0.98), weight: 26),
    TweenSequenceItem(
      tween: Tween(
        begin: 0.98,
        end: 1.0,
      ).chain(CurveTween(curve: const Cubic(0.0, 0.0, 0.2, 1.0))),
      weight: 74,
    ),
  ]);

  static final _slideIn = TweenSequence<Offset>([
    TweenSequenceItem(tween: ConstantTween(const Offset(0, 0.012)), weight: 26),
    TweenSequenceItem(
      tween: Tween(
        begin: const Offset(0, 0.012),
        end: Offset.zero,
      ).chain(CurveTween(curve: const Cubic(0.0, 0.0, 0.2, 1.0))),
      weight: 74,
    ),
  ]);

  static final _fadeOut = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 0.0,
      ).chain(CurveTween(curve: const Cubic(0.4, 0.0, 1.0, 1.0))),
      weight: 32,
    ),
    TweenSequenceItem(tween: ConstantTween(0.0), weight: 68),
  ]);

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: secondaryAnimation,
      builder: (context, child) {
        final leaving = secondaryAnimation.value > 0;
        return IgnorePointer(
          ignoring: leaving,
          child: ExcludeSemantics(
            excluding: leaving,
            child: FadeTransition(
              opacity: _fadeOut.animate(secondaryAnimation),
              child: child,
            ),
          ),
        );
      },
      child: FadeTransition(
        opacity: _fadeIn.animate(primaryAnimation),
        child: SlideTransition(
          position: _slideIn.animate(primaryAnimation),
          child: ScaleTransition(
            scale: _scaleIn.animate(primaryAnimation),
            child: child,
          ),
        ),
      ),
    );
  }
}
